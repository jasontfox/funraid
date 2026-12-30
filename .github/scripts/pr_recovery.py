"""Evaluate simulator recovery using immutable Git objects and injected GitHub reads."""

from copy import deepcopy
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from time import monotonic
from urllib.parse import quote

import ci_gate
import ci_shadow as shadow
import evidence
import publisher
import shadow_proof
from shadow_proof import _without_tokens, recovery_proof
from verify_evidence import (
    CHECKOUT, CHECKOUT_COMMAND, CLOCK_SKEW, JOB_NAMES, MIB, OWNER_ID, SUCCESS, git_id,
    _archive_specs, decode, log_lines, match, merge_parents, positive, read_limited, require,
    step_log, timestamp,
    verify_checkout,
)


PHASES = ("compare", "select", "gate", "publish")
BEFORE_SELECTION = ("compare", "select")
FAILED = {"status": "completed", "conclusion": "failure"}
PUBLISHER_WORKFLOW = 468547338
CHECK_URL = f"https://api.github.com/repos/{shadow.REPOSITORY}/check-runs/"
NONASSIGNMENT = "The job was not acquired by Runner of type hosted even after multiple attempts"
CAPACITY = "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."
OWNER = {"id": OWNER_ID, "login": shadow.OWNER}
JOB_SET = {ci_gate.SELECT, ci_gate.GATE, *ci_gate.DELIVERY, *JOB_NAMES.values()}
ERRORS = shadow.DATA_ERRORS + (IndexError, AttributeError)


def _job_url(run, job):
    return f"{shadow.LINK}/{run['id']}/job/{job['id']}"


def _origin(run, job):
    return f"{run['id']}.{run['run_attempt']}.{job['id']}"


def _association(run, pr):
    entries = run["pull_requests"]
    require(type(entries) is list and len(entries) <= 1, "pull_association")
    for entry in entries:
        match(entry, {"number": pr["number"]}, "pull_association")
        # Native run associations may supply reduced head and base objects.
        for side in ("base", "head"):
            if side in entry:
                match(entry[side], {key: pr[side][key] for key in ("ref", "sha")},
                      "pull_association")
                match(entry[side]["repo"], {"id": pr[side]["repo"]["id"]},
                      "pull_association")
    return bool(entries)


def _run(run, pr):
    shadow.run_identity(run, actor_ids=True)
    match(run, {
        "event": "pull_request", "head_branch": pr["head"]["ref"],
        "head_sha": pr["head"]["sha"],
    }, "recovery_run")
    return _association(run, pr)


def _attempt(snapshot, run, pr):
    records = snapshot["by_run"][run["id"]]
    attempt = records["attempt"]
    _run(attempt, pr)
    match(attempt, {field: run[field] for field in shadow.RUN_FIELDS}, "attempt_identity")
    require(attempt["pull_requests"] == run["pull_requests"], "attempt_association")
    return records


def _jobs(records, run):
    jobs = {}
    ids = set()
    require(type(records["jobs"]) is list, "jobs")
    for job in records["jobs"]:
        name, identifier = job["name"], job["id"]
        require(name in JOB_SET and name not in jobs and positive(identifier)
                and identifier not in ids, "job_identity")
        match(job, {"run_id": run["id"], "run_attempt": run["run_attempt"],
                    "head_sha": run["head_sha"]}, "job_identity")
        if "html_url" in job:
            match(job, {"html_url": _job_url(run, job)}, "job_url")
        jobs[name] = job
        ids.add(identifier)
    return jobs


def _skipped(job):
    match(job, {"status": "completed"}, "skipped_job")
    ci_gate.skipped(job)
    require("runner_name" in job and job["runner_name"] in ("", None), "skipped_runner")


def _job_log(records, job):
    log = records["logs"][job["id"]]
    require(type(log) is bytes and 0 < len(log) <= 8 * MIB, "job_log")
    return log


def _step(job, name, conclusion):
    require(type(job["steps"]) is list, "job_steps")
    matching = [step for step in job["steps"] if step["name"] == name]
    require(len(matching) == 1, "job_step")
    step = matching[0]
    match(step, {"status": "completed", "conclusion": conclusion}, "job_step")
    begin, end = (timestamp(step[field]) for field in ("started_at", "completed_at"))
    require(timestamp(job["started_at"]) <= begin <= end, "step_time")
    if job["status"] == "completed":
        require(end <= timestamp(job["completed_at"]), "step_time")
    return begin, end


def _checkout(records, job, expected=None):
    lines = log_lines(_job_log(records, job))
    interval = _step(job, CHECKOUT, "success")
    if expected is None:
        messages = step_log(lines, interval)
        outputs = [messages[index + 1] for index, message in enumerate(messages[:-1])
                   if CHECKOUT_COMMAND.fullmatch(message)]
        require(len(outputs) == 1 and git_id(outputs[0]), "logged_checkout")
        expected = outputs[0]
    verify_checkout(lines, interval, expected)
    return expected


def _summaries(records, job, name, conclusion, expected):
    lines = log_lines(_job_log(records, job))
    in_step = step_log(lines, _step(job, name, conclusion))
    all_summaries = [line for _, line in lines if line.lstrip().startswith("- Lane")]
    require(all_summaries in expected
            and [line for line in in_step if line.lstrip().startswith("- Lane")] == all_summaries,
            "job_summaries")


def _fresh_selection(records, jobs, run, tree, *reasons):
    expected = [[shadow.summary(lane, tree, "Fresh", "pending", reason, run)
                 for lane in ci_gate.LANES] for reason in reasons]
    _summaries(records, jobs[ci_gate.SELECT], ci_gate.SELECT, "success", expected)


def _merge_tree(commit, base, head):
    require(git_id(commit) and merge_parents(commit) == [commit, base, head], "merge_parents")
    return evidence._object_id(evidence._git("rev-parse", f"{commit}^{{tree}}"))


def _current(snapshot, current_id, attempt, phase, result):
    require(type(snapshot) is dict and snapshot["complete"] is True, "snapshot")
    now = snapshot["now"]
    require(isinstance(now, datetime) and now.utcoffset() == timedelta(0), "snapshot_time")
    pr = snapshot["pr"]
    match(pr, {"state": "open"}, "open_pull")
    if "merged" in pr:
        match(pr, {"merged": False}, "open_pull")
    match(pr["user"], OWNER, "pull_owner")
    require(positive(pr["number"]), "pull_number")
    base, head, merge = snapshot["main"], pr["head"]["sha"], snapshot["merge"]
    require(all(map(git_id, (base, head, merge))) and base != head, "candidate_ids")
    if "merge_commit_sha" in pr:
        match(pr, {"merge_commit_sha": merge}, "pull_merge")
    match(pr["base"], {"ref": "main", "sha": base}, "base")
    shadow.repository(pr["base"]["repo"])
    shadow.repository(pr["head"]["repo"])
    branch = pr["head"]["ref"]
    require(type(branch) is str and bool(branch) and branch != "main", "head_branch")
    require(type(snapshot["runs"]) is list, "runs")
    current = [run for run in snapshot["runs"] if run.get("id") == current_id]
    require(len(current) == 1, "current_run")
    run = current[0]
    _run(run, pr)
    started = timestamp(run["created_at"])
    require(timestamp(pr["created_at"]) <= started <= timestamp(run["updated_at"]) <= now,
            "current_time")

    # A valid newer same-candidate run or a new attempt supersedes a completion.
    if phase == "publish" and (run["run_attempt"] > attempt
                               or _later_run(snapshot, run, pr)):
        return run, None, None, "superseded"
    match(run, {"run_attempt": 1}, "current_attempt")
    require(attempt == 1, "requested_attempt")
    if phase in ("select", "gate"):
        require("conclusion" in run, "current_conclusion")
        match(run, ci_gate.ACTIVE, "active_run")
    elif phase == "publish":
        match(run, SUCCESS, "published_run")
    else:
        require(run["status"] == "completed" and run["conclusion"] in ("success", "failure"),
                "ordinary_run")
    require(not _later_run(snapshot, run, pr), "current_not_latest")
    records = _attempt(snapshot, run, pr)
    jobs = _jobs(records, run)
    selector = jobs[ci_gate.SELECT]

    with _without_tokens():
        tree = _merge_tree(merge, base, head)
        base_blob, merge_blob = publisher.workflow_blob(base), publisher.workflow_blob(merge)
        changed = not evidence.same_policy(base, merge)
        require(merge_blob == base_blob or changed, "workflow_policy")
        if changed:
            shadow.policy_review(pr, head)
        else:
            match(evidence.identity(merge), {"tree": tree}, "current_tree")

    if phase == "select":
        match(snapshot, {"checkout": merge}, "active_checkout")
    if phase == "select" and selector["status"] == "in_progress":
        require("conclusion" in selector, "active_selector")
        match(selector, ci_gate.ACTIVE, "active_selector")
        if selector["id"] in records["logs"] and any(
            step["name"] == CHECKOUT and step["status"] == "completed" for step in selector["steps"]
        ):
            _checkout(records, selector, merge)
    else:
        match(selector, SUCCESS, "selector")
        _checkout(records, selector, merge)

    result.update(pr=pr["number"], base=base, head=head, tree=tree, current_merge=merge)
    if changed and phase in BEFORE_SELECTION:
        if phase == "compare" or selector["status"] == "completed":
            _fresh_selection(records, jobs, run, tree, "policy_changed")
        return run, records, jobs, "policy_changed"
    require(not changed, "policy_changed")
    if phase == "select" and any(jobs[name].get("conclusion") not in (None, "skipped")
                                 for name in JOB_NAMES.values() if name in jobs):
        return run, records, jobs, "unavailable"
    return run, records, jobs, None


def _later_run(snapshot, current, pr):
    start = timestamp(current["created_at"])
    for run in snapshot["runs"]:
        if run is current or not shadow.related(run, current):
            continue
        try:
            _run(run, pr)
            if start < timestamp(run["created_at"]) <= timestamp(run["updated_at"]) <= snapshot["now"]:
                return True
        except ERRORS:
            continue
    return False


def _source(snapshot, current, pr):
    entries = snapshot["runs"]
    require(len(entries) == 2 and entries[1] is current, "run_history")
    source = entries[0]
    source_associated = _run(source, pr)
    if not (source_associated and _association(current, pr)):
        pulls = snapshot["pulls"]
        require(type(pulls) is list, "pull_history")
        matching = []
        for record in pulls:
            match(record["head"], {"ref": pr["head"]["ref"]}, "pull_history_branch")
            require(git_id(record["head"]["sha"]) and positive(record["number"]), "pull_history")
            if record["number"] == pr["number"] or record["head"]["sha"] == pr["head"]["sha"]:
                matching.append(record)
        require(matching == [pr], "unique_pull")
    match(source, {"run_attempt": 1, **FAILED}, "failed_source")
    require(source["id"] != current["id"], "distinct_run")

    prior_done = timestamp(source["updated_at"])
    require(timestamp(pr["created_at"]) <= timestamp(source["created_at"])
            <= prior_done < timestamp(current["created_at"]), "source_order")
    _reopen(snapshot, current, source, prior_done)
    return source


def _reopen(snapshot, current, source, prior_done):
    protected = snapshot["publisher"]
    match(protected, {
        "workflow_id": PUBLISHER_WORKFLOW, "path": ".github/workflows/ci-shadow.yml",
        "event": "workflow_run", "head_branch": "main", "head_sha": snapshot["main"],
        "run_attempt": 1,
        **FAILED,
    }, "protected_publisher")
    shadow.repository(protected["repository"], owner=True)
    shadow.repository(protected["head_repository"])
    require(positive(protected["id"]) and protected["id"] not in (source["id"], current["id"]),
            "publisher_id")
    trigger = protected["workflow_run"]
    _run(trigger, snapshot["pr"])
    match(trigger, {field: source[field] for field in shadow.RUN_FIELDS}, "publisher_trigger")
    require(trigger["pull_requests"] == source["pull_requests"], "publisher_association")

    statuses = snapshot["statuses"]
    require(type(statuses) is list, "status_history")
    statuses = [status for status in statuses if status["context"] == publisher.CONTEXT]
    require(len(statuses) == 1 and positive(statuses[0]["id"]), "protected_status_history")
    status = statuses[0]
    match(status, {"state": "failure", "target_url": f"{shadow.LINK}/{protected['id']}"},
          "protected_failure")
    match(status["creator"], {"id": 41898282, "login": "github-actions[bot]"}, "status_creator")
    if "description" in status:
        match(status, {"description": publisher.DESCRIPTIONS["failure"]}, "status_description")
    if "sha" in status:
        match(status, {"sha": source["head_sha"]}, "status_head")
    posted = timestamp(status["created_at"])
    require(prior_done <= timestamp(protected["created_at"]) <= posted
            <= timestamp(protected["updated_at"]) <= snapshot["now"], "status_order")

    timeline = snapshot["timeline"]
    require(type(timeline) is list, "pull_timeline")
    transitions = [event for event in timeline if event["event"] in ("closed", "reopened")]
    require([event["event"] for event in transitions] == ["closed", "reopened"], "reopen_pair")
    closed, reopened = transitions
    for event in transitions:
        match(event["actor"], OWNER, "reopen_owner")
        if "number" in event:
            match(event, {"number": snapshot["pr"]["number"]}, "timeline_pull")
    match(reopened, {"run_id": current["id"]}, "reopen_attribution")
    require(posted <= timestamp(protected["updated_at"]) < timestamp(closed["created_at"])
            < timestamp(reopened["created_at"])
            <= timestamp(current["created_at"]), "reopen_order")
    disruptive = {"merged", "head_ref_force_pushed", "head_ref_deleted", "head_ref_restored",
                  "base_ref_changed", "base_ref_force_pushed", "converted_to_draft"}
    require(not any(event["event"] in disruptive
                    and timestamp(event["created_at"]) >= timestamp(source["created_at"])
                    for event in timeline), "changed_candidate")


def _nonassignment(records, run, job):
    match(job, {"status": "completed", "conclusion": "cancelled", "runner_id": 0,
                "runner_name": "", "steps": []}, "job_nonassignment")
    check_url = re.fullmatch(re.escape(CHECK_URL) + r"([1-9][0-9]*)", job["check_run_url"])
    require(check_url is not None, "check_url")
    check_id = int(check_url[1])
    check = records["checks"][check_id]
    match(check, {"id": check_id, "details_url": _job_url(run, job), "status": "completed",
                  "conclusion": "cancelled"}, "nonassignment_check")
    match(check["app"], {"id": 15368}, "actions_check")
    if "slug" in check["app"]:
        match(check["app"], {"slug": "github-actions"}, "actions_check")
    if "head_sha" in check:
        match(check, {"head_sha": run["head_sha"]}, "check_head")
    if "url" in check:
        match(check, {"url": job["check_run_url"]}, "check_url")
    annotations = records["annotations"][check_id]
    require(type(annotations) is list, "check_annotations")
    signals = sorted((item["annotation_level"], item["message"]) for item in annotations)
    failure = [("failure", NONASSIGNMENT)]
    require(signals in (failure, [*failure, ("notice", CAPACITY)]), "nonassignment_signals")
    if "output" in check:
        match(check["output"], {"annotations_count": len(annotations)}, "annotation_count")


def _proof(run, lane, job, records, snapshot, commit, result):
    end = timestamp(run["updated_at"]) if run["status"] == "completed" else snapshot["now"]
    require(timestamp(run["created_at"]) - CLOCK_SKEW <= timestamp(job["started_at"])
            <= timestamp(job["completed_at"]) <= end + CLOCK_SKEW, "original_job_time")
    proof = recovery_proof(
        run, lane, commit, records["jobs"], records["artifacts"],
        records["logs"][job["id"]], records["archives"], snapshot["now"],
        base=result["base"], head=result["head"], current_merge=result["current_merge"],
    )
    match(proof, {"job_id": job["id"], "commit": commit, "tree": result["tree"]}, "original_proof")
    return proof


def _retain(snapshot, current, current_jobs, result):
    source = _source(snapshot, current, snapshot["pr"])
    records = _attempt(snapshot, source, snapshot["pr"])
    jobs = _jobs(records, source)
    require(jobs.keys() == JOB_SET, "source_jobs")
    require({job["id"] for job in jobs.values()}.isdisjoint(
        job["id"] for job in current_jobs.values()), "carried_job")
    selector, gate = jobs[ci_gate.SELECT], jobs[ci_gate.GATE]
    match(selector, SUCCESS, "source_selector")
    match(gate, FAILED, "source_gate")
    for name in ci_gate.DELIVERY:
        _skipped(jobs[name])

    commit = _checkout(records, selector)
    base, head, tree = (result[key] for key in ("base", "head", "tree"))
    with _without_tokens():
        require(_merge_tree(commit, base, head) == tree
                and publisher.workflow_blob(commit) == publisher.workflow_blob(base)
                and evidence.same_policy(base, commit), "source_merge")
        match(evidence.identity(commit), {"tree": tree}, "source_tree")
    _fresh_selection(records, jobs, source, tree, "no_verified_source", "history_unavailable")

    missing = [lane for lane in ci_gate.LANES if jobs[JOB_NAMES[lane]]["conclusion"] == "cancelled"]
    require(len(missing) == 1, "missing_lane")
    missing = missing[0]
    retained = next(lane for lane in ci_gate.LANES if lane != missing)
    job = jobs[JOB_NAMES[retained]]
    match(job, SUCCESS, "source_peer")
    _nonassignment(records, source, jobs[JOB_NAMES[missing]])
    _checkout(records, gate, commit)
    expected = []
    for lane in ci_gate.LANES:
        outcome = ("Reject", "unverified", "fresh_proof_rejected") if lane == missing else (
            "Fresh", "success", "verified_proof")
        expected.append(shadow.summary(lane, tree, *outcome, source,
                                       {"job_id": jobs[JOB_NAMES[lane]]["id"]}))
    require([step["name"] for step in gate["steps"]
             if step["conclusion"] not in ("success", "skipped")] == [ci_gate.GATE],
            "unexpected_gate_failure")
    _summaries(records, gate, ci_gate.GATE, "failure", [expected])
    proof = _proof(source, retained, job, records, snapshot, commit, result)
    return source, retained, job, commit, proof["artifacts"]


def _pair(snapshot, current, records, jobs, result, selected, proposed, phase):
    source, lane, old_job, _, original_artifacts = selected
    require(proposed == (lane, source["id"], 1, old_job["id"]), "retention_mismatch")
    fresh = next(other for other in ci_gate.LANES if other != lane)
    _skipped(jobs[JOB_NAMES[lane]])
    job = jobs[JOB_NAMES[fresh]]
    match(job, SUCCESS, "fresh_job")
    gate = jobs[ci_gate.GATE]
    if phase == "publish":
        match(gate, SUCCESS, "publish_gate")
        _checkout(records, gate, result["current_merge"])
        expected = [f"{ci_gate.MARKER} {item} " + (
            f"recover.{_origin(source, old_job)}" if item == lane else "fresh")
                    for item in ci_gate.LANES]
        expected.append(f"{ci_gate.MERGE_MARKER} {result['current_merge']}")
        log = _job_log(records, gate)
        in_step = step_log(log_lines(log), _step(gate, ci_gate.GATE, "success"))
        markers = [line for line in in_step
                   if line.lstrip().startswith((ci_gate.MARKER, ci_gate.MERGE_MARKER))]
        require(markers == expected and log.count(ci_gate.MARKER.encode()) == 2
                and log.count(ci_gate.MERGE_MARKER.encode()) == 1, "publish_markers")
        require(jobs.keys() == JOB_SET, "publish_jobs")
    else:
        require("conclusion" in gate, "running_gate")
        match(gate, ci_gate.ACTIVE, "running_gate")
    for name in ci_gate.DELIVERY:
        if name in jobs:
            _skipped(jobs[name])
    fresh_proof = _proof(current, fresh, job, records, snapshot, result["current_merge"], result)
    require({artifact["id"] for artifact in original_artifacts.values()}.isdisjoint(
        artifact["id"] for artifact in fresh_proof["artifacts"].values()), "carried_artifact")
    result.update(origins={lane: _origin(source, old_job), fresh: _origin(current, job)},
                  links={lane: _job_url(source, old_job), fresh: _job_url(current, job)})


def _result(verdict="block", reason="invalid_current"):
    return dict(verdict=verdict, reason=reason, pr=None, base=None, head=None, tree=None,
                source_merge=None, current_merge=None, retained=None, origins={}, links={})


def _candidate(snapshot, current_id, attempt, phase, proposed):
    result = _result()
    try:
        current, records, jobs, outcome = _current(snapshot, current_id, attempt, phase, result)
    except ERRORS:
        return result
    if outcome == "superseded":
        return _result("ignore", "superseded")

    before = phase in BEFORE_SELECTION
    result.update(verdict="fresh" if before else "block", reason="unavailable" if before else "mismatch")
    if outcome:
        return result
    try:
        if phase == "compare":
            match(current, SUCCESS, "ordinary_run_failure")
            for name in JOB_NAMES.values():
                match(jobs[name], SUCCESS, "ordinary_lane_failure")
            _fresh_selection(records, jobs, current, result["tree"],
                             "no_verified_source", "history_unavailable")
        selected = _retain(snapshot, current, jobs, result)
        source, lane, job, commit, _ = selected
        if before:
            result.update(verdict="retain", reason="eligible", origins={lane: _origin(source, job)})
        else:
            _pair(snapshot, current, records, jobs, result, selected, proposed, phase)
            result.update(verdict="verified", reason="pair_verified")
        result.update(source_merge=commit, retained=lane)
    except ERRORS:
        pass
    return result


def evaluate(current_id, attempt, phase, reader, proposed=None):
    """Reconstruct a recovery decision twice before returning any positive verdict."""
    if not positive(current_id) or not positive(attempt) or phase not in PHASES:
        return _result()
    if attempt != 1 and phase != "publish":
        return _result()
    before = phase in BEFORE_SELECTION
    if before and proposed is not None:
        return _result()
    if not before and not (
        type(proposed) is tuple and len(proposed) == 4 and proposed[0] in ci_gate.LANES
        and all(map(positive, proposed[1:]))
    ):
        return _result("block", "mismatch")
    try:
        snapshot = deepcopy(reader())
    except Exception:
        return _result("fresh", "unavailable") if before else _result("block", "mismatch")
    result = _candidate(snapshot, current_id, attempt, phase, proposed)
    if result["verdict"] not in ("retain", "verified"):
        return result

    try:
        fresh = deepcopy(reader())
        repeated = _candidate(fresh, current_id, attempt, phase, proposed)
        if repeated["verdict"] == "ignore" or (before and repeated["reason"] == "invalid_current"):
            return repeated
        if repeated == result and fresh["now"] >= snapshot["now"]:
            first, latest = (dict(data) for data in (snapshot, fresh))
            del first["now"], latest["now"]
            if first == latest:
                return result
    except Exception:
        pass
    return _result("fresh", "unavailable") if before else _result("block", "mismatch")


class ObservationFailure(Exception):
    """A fixed failure code that may be published in the observer log."""


def _read_observation(path, limit=None, *, gap="transport"):
    try:
        if limit is None:
            return shadow_proof.api(path)
        data = shadow_proof._download(path, limit)
        require(type(data) is bytes and len(data) <= limit, "download_size")
        return data
    except ERRORS:
        raise ObservationFailure(gap) from None


def _pages(path, key=None, *, gap="transport"):
    entries, ids = [], set()
    total = None
    join = "&" if "?" in path else "?"
    for number in range(1, 11):
        response = _read_observation(f"{path}{join}per_page=100&page={number}", gap=gap)
        try:
            page = response
            if key:
                page = response[key]
                count = response["total_count"]
                require(type(count) is int and count >= 0, "page_count")
                if total is None:
                    total = count
                require(total == count, "stable_count")
            require(type(page) is list and len(page) <= 100, "page_length")
            for entry in page:
                require(type(entry) is dict, "page_entry")
                if key or "id" in entry:
                    identifier = entry["id"]
                    require(positive(identifier) and identifier not in ids, "page_id")
                    ids.add(identifier)
            entries.extend(page)
            require(total is None or len(entries) <= total, "excess_entries")
            if len(page) < 100:
                require(total is None or len(entries) == total, "incomplete_entries")
                return entries
        except ERRORS:
            raise ObservationFailure("pagination") from None
    raise ObservationFailure("pagination")


def _observed_utc(value):
    try:
        return timestamp(value).isoformat().replace("+00:00", "Z")
    except ERRORS:
        return None


def _publisher_id(status):
    try:
        match(status, {"context": publisher.CONTEXT, "state": "failure"},
              "protected_failure")
        match(status["creator"], {"id": 41898282, "login": "github-actions[bot]"},
              "status_creator")
        target = re.fullmatch(re.escape(shadow.LINK) + r"/([1-9][0-9]{0,18})",
                              status["target_url"])
        return int(target[1]) if target else None
    except ERRORS:
        return None


def _observer_now():
    return datetime.now(timezone.utc)


class Observer:
    def __init__(self, envelope, env, run_id, attempt):
        self.envelope = envelope
        self.env = env
        self.run_id = run_id
        self.attempt = attempt
        self.gaps = set()
        self.observations = []
        self.current_proofs = []
        self.failure = None
        self.superseded = False

    def _identities(self):
        # Mirror completion's event binding, then establish recency using all pages.
        main = shadow.trusted_main(self.env)
        match(self.envelope, {"action": "completed"}, "event_action")
        shadow.repository(self.envelope["repository"], owner=True)
        event = self.envelope["workflow_run"]
        match(event, {"id": self.run_id, "run_attempt": self.attempt, "status": "completed",
                      "event": "pull_request"}, "observer_event")
        shadow.run_identity(event, actor_ids=True)
        current = _read_observation(f"actions/runs/{self.run_id}")
        shadow.run_identity(current, actor_ids=True)
        match(current, {key: event[key] for key in ("id", "head_sha", "head_branch", "event")},
              "event_run")
        if current["run_attempt"] > self.attempt:
            raise shadow.Ignored
        match(current, {key: event[key] for key in shadow.RUN_FIELDS if key != "updated_at"},
              "event_run")
        require(self.attempt == 1, "observer_attempt")
        head, branch = current["head_sha"], current["head_branch"]
        query = quote(f"{shadow.OWNER}:{branch}", safe="")
        pulls = _pages(f"pulls?state=all&head={query}")
        opened = [record for record in pulls if record.get("state") == "open"
                  and record.get("head", {}).get("ref") == branch
                  and record["head"].get("sha") == head]
        number, _, base, _ = shadow.pull_identity(opened, "main", head, branch)
        require(base == main and positive(number), "protected_base")
        pr = opened[0]
        _run(current, pr)
        _run(event, pr)
        require(current["pull_requests"] == event["pull_requests"], "event_pull")
        runs = _pages(f"actions/workflows/{shadow.WORKFLOW_ID}/runs?"
                      f"event=pull_request&head_sha={head}", "workflow_runs")
        related = []
        for run in runs:
            match(run, {"event": "pull_request", "head_sha": head}, "run_query")
            require(isinstance(run.get("head_branch"), str) and bool(run["head_branch"]),
                    "run_history_branch")
            if run["head_branch"] == branch:
                # A missing repository record cannot prove the run is unrelated.
                repository_id = run["head_repository"]["id"]
                require(positive(repository_id), "run_history_repository")
                if repository_id == pr["head"]["repo"]["id"]:
                    related.append(run)
        runs = related
        require(any(run["id"] == self.run_id for run in runs), "missing_current")
        for run in runs:
            if run["id"] == self.run_id:
                _run(run, pr)
                match(run, {key: current[key] for key in shadow.RUN_FIELDS}, "current_history")
                require(run["pull_requests"] == current["pull_requests"], "history_pull")
        runs.sort(key=lambda run: timestamp(run["created_at"]))
        starts = [timestamp(run["created_at"]) for run in runs]
        require(len(set(starts)) == len(starts), "ambiguous_history")
        if runs[-1]["id"] != self.run_id:
            _run(runs[-1], pr)
            require(timestamp(runs[-1]["updated_at"]) <= _observer_now(), "newer_run_time")
            raise shadow.Ignored
        merge = shadow.pull_merge(number, base, head)
        snapshot = dict(pr=pr, main=main, merge=merge, pulls=pulls, runs=runs,
                        timeline=[], statuses=[], publisher=None, by_run={}, complete=True)
        return snapshot

    def _attribution(self, snapshot):
        pr, runs = snapshot["pr"], snapshot["runs"]
        timeline = _pages(f"issues/{pr['number']}/timeline", gap="timeline")
        statuses = _pages(f"commits/{pr['head']['sha']}/statuses")
        snapshot.update(timeline=timeline, statuses=statuses)
        protected_statuses = [item for item in statuses if item.get("context") == publisher.CONTEXT]
        if len(runs) == 1:
            if not protected_statuses:
                self.gaps.add("status")
            return
        if len(runs) != 2:
            self.gaps.add("history")
        source = runs[-2]
        current = runs[-1]
        transitions = [event for event in timeline if event.get("event") in ("closed", "reopened")]
        try:
            closed, reopened = transitions
            match(closed, {"event": "closed"}, "closed_event")
            match(reopened, {"event": "reopened", "run_id": current["id"]}, "reopen_link")
            for event in transitions:
                match(event["actor"], OWNER, "event_owner")
            require(timestamp(source["updated_at"]) < timestamp(closed["created_at"])
                    < timestamp(reopened["created_at"]) <= timestamp(current["created_at"]),
                    "reopen_order")
        except ERRORS:
            self.gaps.add("reopen_link")

        failure_publishers = [identifier for item in protected_statuses
                              if (identifier := _publisher_id(item)) is not None]
        publisher_id = failure_publishers[0] if len(failure_publishers) == 1 else None
        if len(protected_statuses) != 1:
            self.gaps.add("status")
        if publisher_id is None or publisher_id in (source["id"], current["id"]):
            self.gaps.update(("status", "publisher_link"))
            return
        protected = _read_observation(f"actions/runs/{publisher_id}")
        snapshot["publisher"] = protected
        try:
            match(protected, {"id": publisher_id}, "publisher_id")
            # The evaluator also checks the protected workflow and all event ordering.
            trigger = protected["workflow_run"]
            _run(trigger, pr)
            match(trigger, {key: source[key] for key in shadow.RUN_FIELDS}, "publisher_trigger")
            require(trigger["pull_requests"] == source["pull_requests"], "publisher_association")
        except ERRORS:
            self.gaps.add("publisher_link")
        if "reopen_link" not in self.gaps and "publisher_link" not in self.gaps:
            try:
                _reopen(snapshot, current, source, timestamp(source["updated_at"]))
            except ERRORS:
                self.gaps.add("history")

    def _check(self, records, run, job):
        url = job.get("check_run_url")
        check_url = re.fullmatch(re.escape(CHECK_URL) + r"([1-9][0-9]{0,18})",
                                 url if isinstance(url, str) else "")
        if check_url is None:
            self.gaps.add("check")
            return False
        check_id = int(check_url[1])
        path = f"check-runs/{check_id}"
        check = _read_observation(path)
        annotations = _pages(f"{path}/annotations")
        try:
            match(check, {"id": check_id, "details_url": _job_url(run, job),
                          "head_sha": run["head_sha"], "status": job["status"],
                          "conclusion": job["conclusion"]}, "job_check")
            match(check["app"], {"id": 15368}, "actions_check")
            if "url" in check:
                match(check, {"url": url}, "check_url")
            if "slug" in check["app"]:
                match(check["app"], {"slug": "github-actions"}, "actions_check")
        except ERRORS:
            self.gaps.add("check")
            return False
        try:
            match(check["output"], {"annotations_count": len(annotations)}, "annotation_count")
        except ERRORS:
            raise ObservationFailure("pagination") from None
        records["checks"][check_id] = check
        records["annotations"][check_id] = annotations
        return True

    def _log(self, records, job, limit):
        data = _read_observation(f"actions/jobs/{job['id']}/logs", limit)
        if data:
            records["logs"][job["id"]] = data
        else:
            self.gaps.add("log")

    def _archives(self, records, run, lane):
        for name, _, limit, _ in _archive_specs(lane, run["run_attempt"]):
            matches = [artifact for artifact in records["artifacts"] if artifact.get("name") == name]
            if len(matches) != 1 or matches[0].get("expired") is not False:
                self.gaps.add("archive")
                continue
            artifact_id = matches[0]["id"]
            data = _read_observation(f"actions/artifacts/{artifact_id}/zip", limit)
            if data:
                records["archives"][artifact_id] = data
            else:
                self.gaps.add("archive")

    def _collect(self, snapshot, run, fetched):
        _run(run, snapshot["pr"])
        run_id, attempt = run["id"], run["run_attempt"]
        path = f"actions/runs/{run_id}/attempts/{attempt}"
        records = dict(attempt=_read_observation(path), jobs=_pages(f"{path}/jobs", "jobs"),
                       artifacts=_pages(f"actions/runs/{run_id}/artifacts", "artifacts"),
                       logs={}, archives={}, checks={}, annotations={})
        snapshot["by_run"][run_id] = records
        _attempt(snapshot, run, snapshot["pr"])
        jobs = _jobs(records, run)
        for name in (ci_gate.SELECT, ci_gate.GATE):
            job = jobs.get(name)
            if job and job["status"] == "completed" and job["conclusion"] not in ("skipped", None):
                self._log(records, job, 8 * MIB)
        commit = None
        try:
            selector = jobs[ci_gate.SELECT]
            match(selector, SUCCESS, "selector_success")
            commit = _checkout(records, selector)
        except ERRORS:
            self.gaps.add("log")
        if commit is not None and commit not in fetched:
            try:
                require(shadow_proof.fetch(commit) == commit, "fetched_selector")
            except ERRORS:
                raise ObservationFailure("transport") from None
            fetched.add(commit)
        if run_id == self.run_id:
            snapshot["checkout"] = commit
        checks = {}
        for lane in ci_gate.LANES:
            job = jobs.get(JOB_NAMES[lane])
            if job is None:
                self.gaps.add("proof")
                continue
            checks[lane] = self._check(records, run, job)
            if job["status"] == "completed" and job["conclusion"] == "success":
                self._log(records, job, 64 * MIB)
                self._archives(records, run, lane)
        return run, records, jobs, commit, checks

    def _inspect(self, snapshot, collected):
        pr, merge = snapshot["pr"], snapshot["merge"]
        base, head = snapshot["main"], pr["head"]["sha"]
        with _without_tokens():
            tree = _merge_tree(merge, base, head)
        identity = dict(base=base, head=head, current_merge=merge, tree=tree)
        observations, proofs = [], set()
        for run, records, jobs, commit, checks in collected:
            for lane in ci_gate.LANES:
                if lane not in checks:
                    continue
                job = jobs[JOB_NAMES[lane]]
                assigned = positive(job.get("runner_id"))
                proof = {}
                outcome = "unavailable"
                if checks[lane]:
                    try:
                        if job["conclusion"] == "success":
                            require(commit is not None and (run["id"] != self.run_id
                                    or commit == merge), "current_selector_commit")
                            proof = _proof(run, lane, job, records, snapshot, commit, identity)
                            outcome = "verified"
                            if run["id"] == self.run_id:
                                proofs.add(lane)
                        elif job["conclusion"] == "skipped":
                            _skipped(job)
                            outcome = "skipped"
                        elif assigned and job["status"] == "completed":
                            outcome = "failed"
                        else:
                            _nonassignment(records, run, job)
                            outcome = "unassigned"
                    except ERRORS:
                        self.gaps.add("proof")
                observations.append(dict(
                    run_id=run["id"], attempt=run["run_attempt"], job_id=job["id"], lane=lane,
                    url=_job_url(run, job), created_at=_observed_utc(job.get("created_at")),
                    started_at=_observed_utc(job.get("started_at")),
                    completed_at=_observed_utc(job.get("completed_at")), assigned=assigned,
                    outcome=outcome, artifacts=proof.get("artifacts", {}),
                    expires_at=proof.get("expires_at"),
                ))
        self.observations = observations
        self.current_proofs.append(proofs == set(ci_gate.LANES))

    def read(self):
        try:
            # Drop prior observations before the final read, including if it fails.
            self.observations = []
            snapshot = self._identities()
            snapshot["now"] = _observer_now()
            self._attribution(snapshot)
            fetched = {snapshot["merge"]}
            collected = []
            for run in snapshot["runs"][-2:]:
                try:
                    collected.append(self._collect(snapshot, run, fetched))
                except ERRORS:
                    if run["id"] == self.run_id:
                        raise
                    self.gaps.add("history")
                    snapshot["by_run"].pop(run["id"], None)
            snapshot["now"] = _observer_now()
            self._inspect(snapshot, collected)
            return snapshot
        except shadow.Ignored:
            self.superseded = True
            raise
        except ObservationFailure as exc:
            self.failure = exc.args[0]
            raise
        except ERRORS as exc:
            if isinstance(exc, (OSError, subprocess.SubprocessError, json.JSONDecodeError, UnicodeError)) or str(exc) in (
                "acquisition command failed", "response exceeds size limit",
            ):
                self.failure = "transport"
            else:
                self.gaps.add("candidate")
            raise


def main(argv=None, env=None):
    start = monotonic()
    args = list(sys.argv[1:] if argv is None else argv)
    env = os.environ if env is None else env
    run_id = attempt = None
    result, observations, gaps, status = _result(), [], set(), 0
    try:
        require(len(args) == 5 and args[0] == "compare", "compare_usage")
        options = dict(zip(args[1::2], args[2::2]))
        require(options.keys() == {"--run-id", "--attempt"}, "compare_options")
        require(all(publisher.RUN_ID.fullmatch(value) for value in options.values()), "compare_ids")
        run_id, attempt = int(options["--run-id"]), int(options["--attempt"])
        workflow_ref = f"{shadow.REPOSITORY}/.github/workflows/ci-shadow.yml@refs/heads/main"
        require(git_id(env["GITHUB_SHA"]), "observer_sha")
        match(env, {"GITHUB_EVENT_NAME": "workflow_run", "GITHUB_WORKFLOW_SHA": env["GITHUB_SHA"],
                    "GITHUB_WORKFLOW_REF": workflow_ref}, "observer_workflow")
        require(publisher.RUN_ID.fullmatch(env["GITHUB_RUN_ID"]), "observer_run")
        envelope = decode(read_limited(Path(env["GITHUB_EVENT_PATH"]), 8 * MIB))
        match(envelope["workflow_run"], {"id": run_id, "run_attempt": attempt}, "command_event")
    except ERRORS:
        gaps.add("invalid_invocation")
        status = 1
    else:
        observer = Observer(envelope, env, run_id, attempt)
        if attempt == 1:
            result = evaluate(run_id, attempt, "compare", observer.read)
        else:
            observer.gaps.add("candidate")
        gaps, observations = observer.gaps, observer.observations
        if observer.failure:
            result = _result()
            gaps.add(observer.failure)
            status = 1
        elif observer.superseded:
            result = _result("ignore", "superseded")
        elif "candidate" in gaps or result["verdict"] == "block":
            result = _result()
            gaps.add("candidate")
        elif result["verdict"] == "retain" and (gaps or observer.current_proofs != [True, True]):
            result.update(verdict="fresh", reason="unavailable", retained=None,
                          source_merge=None, origins={}, links={})
            if observer.current_proofs != [True, True]:
                gaps.add("proof")
    result.update(run_id=run_id, attempt=attempt, elapsed_ms=int((monotonic() - start) * 1000),
                  gaps=sorted(gaps), observations=observations)
    print(json.dumps(result, separators=(",", ":")))
    return status


if __name__ == "__main__":
    raise SystemExit(main())
