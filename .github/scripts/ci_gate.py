"""Select and independently verify original simulator coverage for an integration run."""

import os
import re
import sys
from time import sleep
from urllib.parse import quote

import ci_shadow as shadow
import evidence
from shadow_proof import _download, _without_tokens, proof
from verify_evidence import JOB_NAMES, MIB, SUCCESS, git_id, log_lines, match, positive, require, timestamp


LANES = ("26", "27")
SELECT = "Select simulator coverage"
GATE = "Verify simulator coverage"
DELIVERY = ("Upload internal TestFlight build", "Confirm internal TestFlight build")
ACTIVE = {"status": "in_progress", "conclusion": None}
DECIMAL = r"[1-9][0-9]{0,18}"
REUSE = rf"{DECIMAL}\.{DECIMAL}\.{DECIMAL}"
MARKER = "FUNRAID_PROOF"
MERGE_MARKER = "FUNRAID_MERGE"
DECISION = re.compile(rf"fresh|{REUSE}")
PR_DECISION = re.compile(rf"{DECISION.pattern}|docs")
MARKER_LINE = re.compile(rf"{MARKER} (26|27) ({PR_DECISION.pattern})")


class CoverageRejected(ValueError):
    def __init__(self, lines):
        super().__init__("lane_proof_rejected")
        self.lines = lines


def active(env):
    run_id, attempt = (env[key] for key in ("GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT"))
    require(all(re.fullmatch(DECIMAL, value) for value in (run_id, attempt)), "run_inputs")
    run = shadow.api(f"actions/runs/{run_id}")
    match(run, {"id": int(run_id), "run_attempt": int(attempt), **ACTIVE}, "active_run")
    match(env, {"GITHUB_REPOSITORY": shadow.REPOSITORY, "GITHUB_EVENT_NAME": run["event"]},
          "run_environment")
    return run


def association(run, number):
    records = run.get("pull_requests", [])
    require(type(records) is list, "run_pull_requests")
    if records:
        require(len(records) == 1 and positive(records[0]["number"]), "run_pull_requests")
        match(records[0], {"number": number}, "run_pull_requests")


def target(run):
    shadow.run_identity(run)
    require(run["event"] == "pull_request" and shadow.latest(run), "latest_run")
    main = shadow.branch_tip("main")
    require(shadow.fetch(main) == main, "base_fetch")
    branch, head = run["head_branch"], run["head_sha"]
    query = quote(f"{shadow.OWNER}:{branch}", safe="")
    records = shadow.api(f"pulls?state=open&head={query}&per_page=100")
    number, ref, commit, base, parent, changed = shadow.pull_target(records, "main", head, branch)
    require(ref == branch and base == main, "pull_ref")
    association(run, number)
    with _without_tokens():
        tree = evidence._object_id(evidence._git("rev-parse", f"{commit}^{{tree}}"))
    return main, main, number, commit, base, parent, tree, not changed, changed


def docs_eligible(run, resolved):
    _, _, _, commit, base, _, _, main_matches, changed = resolved
    if (run["event"] != "pull_request" or run["head_branch"].startswith("release/")
            or changed or not main_matches):
        return False
    with _without_tokens():
        return evidence.docs_only(base, commit)


def checkout(env, commit):
    with _without_tokens():
        head = evidence._object_id(evidence._git("rev-parse", "HEAD"))
    require(env["GITHUB_SHA"] == head == commit, "current_checkout")


def recheck(run, expected, env):
    if env is None:
        fresh = shadow.refresh_run(run)
    else:
        fresh = active(env)
        # The update timestamp can advance as jobs finish in the same attempt.
        match(fresh, {field: run[field] for field in shadow.RUN_FIELDS if field != "updated_at"},
              "run_changed")
    require(target(fresh) == expected, "target_changed")
    if env is not None:
        checkout(env, expected[3])


def history():
    return [run for run in shadow.workflow_runs("status=success")
            if isinstance(run, dict) and run.get("event") == "pull_request"]


def selection(run, tree, changed):
    runs = []
    reason = "policy_changed" if changed else "no_verified_source"
    if not changed:
        try:
            runs = history()
        except shadow.DATA_ERRORS:
            reason = "history_unavailable"
    cutoff = timestamp(run["created_at"])
    decisions, lines = {}, []
    for lane in LANES:
        source = shadow.source_match(lane, tree, cutoff, run, runs=runs) if runs else None
        decisions[lane] = "fresh"
        if source is not None:
            prior, result = source
            decisions[lane] = f"{prior['id']}.{prior['run_attempt']}.{result['job_id']}"
            require(re.fullmatch(REUSE, decisions[lane]), "source_identity")
        lines.append(shadow.summary(lane, tree, "Reuse" if source else "Fresh", "pending",
                                    "verified_source" if source else reason, run, source=source))
    return decisions, lines


def select(env):
    run = active(env)
    resolved = target(run)
    _, _, _, commit, _, _, tree, main_matches, changed = resolved
    checkout(env, commit)
    if docs_eligible(run, resolved):
        decisions = dict.fromkeys(LANES, "docs")
        lines = [shadow.summary(lane, tree, "Docs", "pending", "docs_only", run) for lane in LANES]
    else:
        decisions, lines = selection(run, tree, changed or not main_matches)
    recheck(run, resolved, env)
    with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
        for lane in LANES:
            output.write(f"lane{lane}={decisions[lane]}\n")
    return lines


def jobs(run, completed, *, observe=False):
    path = f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs?per_page=100"
    response = shadow.api(path)
    records = response["jobs"]
    require(type(records) is list and len(records) <= 100, "job_list")
    match(response, {"total_count": len(records)}, "job_list")
    selected = {}
    expected = {SELECT, *JOB_NAMES.values()}
    if completed:
        expected.add(GATE)
    if observe:
        expected.update(DELIVERY)
    ids = set()
    for record in records:
        job_id = record["id"]
        require(positive(job_id) and job_id not in ids, "job_id")
        ids.add(job_id)
        name = record["name"]
        if name not in expected:
            require(not observe, "unexpected_job")
            continue
        require(name not in selected, "duplicate_job")
        match(record, {"run_id": run["id"], "run_attempt": run["run_attempt"],
                       "head_sha": run["head_sha"], "status": "completed"}, "job_identity")
        selected[name] = record
    require(selected.keys() == expected, "missing_job")
    match(selected[SELECT], SUCCESS, "selector_failed")
    if completed:
        match(selected[GATE], SUCCESS, "gate_failed")
    if observe:
        for name in DELIVERY:
            skipped(selected[name])
    return selected


def fresh(run, lane, job, commit, base, head, tree, current, *, reviewed_commit=None):
    match(job, SUCCESS, "simulator_failed")
    options = {} if current is None else {"current": current}
    if reviewed_commit is not None:
        options["reviewed_commit"] = reviewed_commit
    for attempt in range(3 if current else 1):
        try:
            result = proof(run, lane, commit, base, head, **options)
            break
        except shadow.DATA_ERRORS:
            if current is None or attempt == 2:
                raise
            sleep(10)
    match(result, {"commit": commit, "tree": tree, "job_id": job["id"]}, "fresh_proof")
    return result


def skipped(job):
    match(job, {"conclusion": "skipped", "steps": []}, "simulator_not_skipped")
    runner = job["runner_id"]
    require(runner is None or type(runner) is int and runner == 0, "skipped_runner")


def reuse(run, lane, job, decision, tree, runs):
    skipped(job)
    run_id, attempt, job_id = map(int, decision.split("."))
    matching = [entry for entry in runs if isinstance(entry, dict) and entry.get("id") == run_id]
    require(len(matching) == 1 and run_id != run["id"], "source_missing")
    source = matching[0]
    match(source, {"id": run_id, "run_attempt": attempt}, "source_attempt")
    verified = shadow.source_match(lane, tree, timestamp(run["created_at"]), run, runs=matching)
    require(verified is not None, "source_unverified")
    match(verified[1], {"job_id": job_id, "tree": tree}, "source_proof")
    return verified


def verify(run, resolved, decisions, records, env, *, reviewed_commit=None, sources=None):
    _, _, _, commit, base, head, tree, main_matches, changed = resolved
    require(set(decisions) == set(LANES) and all(
        PR_DECISION.fullmatch(decision) for decision in decisions.values()
    ), "lane_decisions")
    docs = docs_eligible(run, resolved)
    docs_markers = sum(decision == "docs" for decision in decisions.values())
    require(docs_markers == (len(LANES) if docs else 0), "docs_policy")
    if reviewed_commit is not None:
        require(env is None and reviewed_commit == commit and changed and not main_matches
                and run["event"] == "pull_request" and git_id(base) and git_id(head),
                "reviewed_commit")
        match(run, SUCCESS, "completed_run")
    if changed:
        require(all(decision == "fresh" for decision in decisions.values()), "source_policy")
    if not docs and any(decision != "fresh" for decision in decisions.values()):
        require(main_matches and not changed, "source_policy")
        runs = history()
    else:
        runs = []
    current = None if env is None else (run["id"], run["run_attempt"])
    lines, verified_sources = [], []
    rejected = False
    for lane in LANES:
        job = records[JOB_NAMES[lane]]
        decision = decisions[lane]
        result = {"job_id": job["id"]}
        if decision == "docs":
            skipped(job)
            lines.append(shadow.summary(lane, tree, "Docs", "skipped", "docs_only", run, result))
            continue
        try:
            if decision == "fresh":
                result = fresh(run, lane, job, commit, base, head, tree, current,
                               reviewed_commit=reviewed_commit)
                source = None
            else:
                source = reuse(run, lane, job, decision, tree, runs)
                verified_sources.append(source[0])
        except shadow.DATA_ERRORS:
            rejected = True
            reason = "fresh_proof_rejected" if decision == "fresh" else "source_proof_rejected"
            lines.append(shadow.summary(lane, tree, "Reject", "unverified", reason, run, result))
            continue
        lines.append(shadow.summary(lane, tree, "Fresh" if source is None else "Reuse",
                                    job["conclusion"], "verified_proof", run, result, source))
    if rejected:
        raise CoverageRejected(lines)
    for source in verified_sources:
        shadow.refresh_run(source)
    recheck(run, resolved, env)
    require(jobs(run, completed=env is None, observe=env is None) == records, "jobs_changed")
    if sources is not None:
        sources.extend(verified_sources)
    return lines


def gate(env):
    run = active(env)
    resolved = target(run)
    checkout(env, resolved[3])
    decisions = {lane: env[f"LANE{lane}"] for lane in LANES}
    lines = verify(run, resolved, decisions, jobs(run, completed=False), env)
    markers = [f"{MARKER} {lane} {decisions[lane]}" for lane in LANES]
    return [*markers, f"{MERGE_MARKER} {resolved[3]}", *lines]


def markers(log, commit):
    decisions = {}
    merges = []
    for _, message in log_lines(log):
        if message.lstrip().startswith(MERGE_MARKER):
            merges.append(message)
        if not message.lstrip().startswith(MARKER):
            continue
        hit = MARKER_LINE.fullmatch(message)
        require(hit is not None and hit[1] not in decisions, "invalid_marker")
        decisions[hit[1]] = hit[2]
    require(set(decisions) == set(LANES) and log.count(MARKER.encode()) == len(LANES),
            "missing_or_malformed_marker")
    require(merges == [f"{MERGE_MARKER} {commit}"] and log.count(MERGE_MARKER.encode()) == 1,
            "missing_or_malformed_merge_marker")
    return decisions


def observe(run, *, sources=None):
    try:
        match(run, SUCCESS, "completed_run")
        resolved = target(run)
        reviewed_commit = None
        if resolved[-1]:
            with _without_tokens():
                protected = evidence._object_id(evidence._git("rev-parse", "HEAD"))
            require(protected == resolved[0], "protected_checkout")
            reviewed_commit = resolved[3]
        records = jobs(run, completed=True, observe=True)
        log = _download(f"actions/jobs/{records[GATE]['id']}/logs", 8 * MIB)
        decisions = markers(log, resolved[3])
        return verify(run, resolved, decisions, records, env=None, reviewed_commit=reviewed_commit,
                      sources=sources)
    except shadow.DATA_ERRORS:
        raise ValueError("gate_observation_rejected") from None


def main():
    env = dict(os.environ)
    failure = "invalid_gate_command"
    try:
        require(len(sys.argv) == 2 and sys.argv[1] in ("select", "gate"), failure)
        operation = sys.argv[1]
        failure = f"{operation}_rejected"
        lines = {"select": select, "gate": gate}[operation](env)
        status = 0
    except CoverageRejected as error:
        status, lines = 1, error.lines
    except shadow.DATA_ERRORS:
        status, lines = 1, [f"- Reject | {failure}"]
    try:
        if "GITHUB_STEP_SUMMARY" in env:
            with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as output:
                summary = [line for line in lines if not line.startswith((MARKER, MERGE_MARKER))]
                output.write("\n".join(summary) + "\n")
    except OSError:
        status, lines = 1, ["- Reject | summary_unavailable"]
    print("\n".join(lines))
    return status


if __name__ == "__main__":
    raise SystemExit(main())
