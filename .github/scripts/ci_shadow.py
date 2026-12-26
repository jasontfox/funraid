"""Compare verified hosted simulator results without granting reuse authority."""

from datetime import datetime, timezone
import os
from pathlib import Path
import re
import subprocess
from urllib.parse import quote

import evidence
from shadow_proof import _without_tokens, api, fetch, proof
from verify_evidence import (
    MIB, OWNER_ID, REPOSITORY_ID, SUCCESS, WORKFLOW_IDS, decode, git_id, match,
    merge_parents, positive, read_limited, require, timestamp,
)

OWNER = "jasontfox"
REPOSITORY = f"{OWNER}/funraid"
LINK = f"https://github.com/{REPOSITORY}/actions/runs"
WORKFLOW_ID = WORKFLOW_IDS["27"]
WORKFLOW_PATH = evidence.WORKFLOWS["27"]
RUN_FIELDS = (
    "id", "run_attempt", "head_sha", "workflow_id", "path", "event", "head_branch",
    "status", "conclusion", "created_at", "updated_at",
)
DATA_ERRORS = (ValueError, KeyError, TypeError, OSError, OverflowError, RecursionError, subprocess.SubprocessError)


class Ignored(Exception):
    pass


def repository(record, *, owner=False):
    match(record, {"id": REPOSITORY_ID, "full_name": REPOSITORY}, "repository")
    if owner:
        match(record["owner"], {"id": OWNER_ID, "login": OWNER}, "repository_owner")


def branch_tip(branch):
    record = api(f"branches/{quote(branch, safe='')}")
    match(record, {"name": branch}, "branch")
    if branch in ("main", "develop"):
        match(record, {"protected": True}, "branch_protection")
    sha = record["commit"]["sha"]
    require(git_id(sha), "branch_sha")
    return sha


def trusted_main(env):
    match(env, {
        "GITHUB_REPOSITORY": REPOSITORY,
        "GITHUB_REF": "refs/heads/main",
        "GITHUB_REF_PROTECTED": "true",
    }, "observer_environment")
    sha = env["GITHUB_SHA"]
    require(git_id(sha) and branch_tip("main") == sha, "main_changed")
    with _without_tokens():
        require(evidence._object_id(evidence._git("rev-parse", "HEAD")) == sha, "observer_checkout")
    return sha


def run_identity(run):
    match(run, {"workflow_id": WORKFLOW_ID, "path": WORKFLOW_PATH}, "workflow")
    repository(run["repository"], owner=True)
    repository(run["head_repository"])
    for field in ("actor", "triggering_actor"):
        match(run[field], {"login": OWNER}, "run_actor")
    require(positive(run["id"]) and positive(run["run_attempt"]), "run_id")
    require(git_id(run["head_sha"]) and isinstance(run["head_branch"], str)
            and bool(run["head_branch"]), "run_head")
    require(timestamp(run["created_at"]) <= timestamp(run["updated_at"]), "run_time")


def refresh_run(run):
    fresh = api(f"actions/runs/{run['id']}")
    run_identity(fresh)
    match(fresh, {field: run[field] for field in RUN_FIELDS}, "run_changed")
    return fresh


def workflow_runs(query):
    records = api(f"actions/workflows/{WORKFLOW_ID}/runs?per_page=20&{query}")
    runs = records["workflow_runs"]
    require(type(runs) is list and len(runs) <= 20, "run_list")
    return runs


def related(run, current):
    return (
        isinstance(run, dict)
        and run.get("head_branch") == current["head_branch"]
        and run.get("head_sha") == current["head_sha"]
        and run.get("event") == current["event"]
        and isinstance(run.get("head_repository"), dict)
        and run["head_repository"].get("id") == REPOSITORY_ID
    )


def latest(run):
    query = f"event={run['event']}&head_sha={run['head_sha']}"
    matching = [entry for entry in workflow_runs(query) if related(entry, run)]
    require(bool(matching), "latest_run_missing")
    for entry in matching:
        require(positive(entry["id"]), "latest_run_id")
    newest = max(matching, key=lambda entry: (timestamp(entry["created_at"]), entry["id"]))
    return newest["id"] == run["id"]


def eligible_event(run, lane):
    return run["event"] == "pull_request" or (
        lane == "27" and run["event"] == "push" and run["head_branch"] == "develop"
    )


def completion(envelope):
    event = envelope["workflow_run"]
    workflow = event["workflow_id"]
    require(positive(workflow) and workflow == WORKFLOW_ID and positive(event["id"]), "event_workflow")
    run = api(f"actions/runs/{event['id']}")
    match(run, {key: event[key] for key in ("id", "run_attempt", "head_sha", "workflow_id")},
          "stale_completion")
    match(run, {"workflow_id": WORKFLOW_ID, "path": WORKFLOW_PATH}, "workflow")
    if not eligible_event(run, "27"):
        raise Ignored("unrelated_completion")
    run_identity(run)
    if not latest(run):
        raise Ignored("superseded_completion")
    return run


def policy_review(record, head):
    body = record["body"]
    require(isinstance(body, str), "policy_review")
    notes = [line for line in body.splitlines() if line.startswith("CI policy reviewed")]
    require(notes == [f"CI policy reviewed: {head}"], "policy_review")


def pull_target(records, base, head, branch=None):
    require(type(records) is list and len(records) == 1, "pull_count")
    record = records[0]
    match(record, {"state": "open"}, "pull_state")
    number = record["number"]
    require(positive(number), "pull_number")
    match(record["user"], {"id": OWNER_ID, "login": OWNER}, "pull_actor")
    repository(record["base"]["repo"])
    repository(record["head"]["repo"])
    match(record["base"], {"ref": base, "sha": branch_tip(base)}, "pull_base")
    match(record["head"], {"sha": head}, "pull_head")
    head_ref = record["head"]["ref"]
    require(isinstance(head_ref, str), "pull_ref")
    if branch is None:
        require(head_ref.startswith("release/") and len(head_ref) > len("release/"), "release_ref")
    else:
        require(head_ref == branch, "pull_branch")

    require(branch_tip(head_ref) == head, "pull_head_changed")
    commit = fetch(f"refs/pull/{number}/merge")
    base_sha = record["base"]["sha"]
    with _without_tokens():
        require(git_id(commit) and base_sha != head
                and merge_parents(commit) == [commit, base_sha, head], "pull_merge")
        changed = not evidence.same_policy(base_sha, commit)
    if changed:
        policy_review(record, head)
    return number, head_ref, commit, base_sha, head, changed


def completed_target(run):
    branch, head = run["head_branch"], run["head_sha"]
    if run["event"] == "push":
        require(branch_tip("develop") == head and fetch(head) == head, "develop_changed")
        return None, branch, head, None, None, False
    query = f"pulls?state=open&base=develop&head={quote(f'{OWNER}:{branch}', safe='')}"
    return pull_target(api(query), "develop", head, branch)


def manual_target(envelope, env):
    match(env, {"GITHUB_ACTOR": OWNER, "GITHUB_TRIGGERING_ACTOR": OWNER}, "dispatch_actor")
    inputs = envelope["inputs"]
    number, head = inputs["pr"], inputs["head"]
    require(isinstance(number, str) and re.fullmatch(r"[1-9][0-9]{0,18}", number)
            and git_id(head), "dispatch_inputs")
    record = api(f"pulls/{number}")
    match(record, {"number": int(number)}, "dispatch_pull")
    return pull_target([record], "main", head)


def source_match(lane, tree, cutoff, current, runs=None):
    # During staging only the dormant gate searches for develop push proofs in lane 26.
    staged_gate = runs is not None
    try:
        if runs is None:
            runs = workflow_runs("status=success")
    except DATA_ERRORS:
        return None
    for run in runs:
        try:
            run_identity(run)
            match(run, SUCCESS, "source_attempt")
            if (not eligible_event(run, "27" if staged_gate else lane)
                    or (current and run["id"] == current["id"])
                    or timestamp(run["updated_at"]) >= cutoff):
                continue
            # A push tests its head tree. A PR can test a different merge tree.
            hint = api(f"git/commits/{run['head_sha']}")["tree"]["sha"]
            require(git_id(hint), "source_hint")
            if run["event"] == "push" and hint != tree:
                continue
            source = proof(refresh_run(run), lane)
            if source["tree"] == tree and positive(source["job_id"]):
                return run, source
        except DATA_ERRORS:
            continue
    return None


def identity_link(run, result):
    if run is None:
        return "unavailable"
    run_url = f"{LINK}/{run['id']}"
    identity = f"[{run['id']} attempt {run['run_attempt']}]({run_url}/attempts/{run['run_attempt']})"
    if result is not None:
        job = result["job_id"]
        require(positive(job), "summary_job")
        identity += f" [job {job}]({run_url}/job/{job})"
    return identity


def summary(lane, tree, prediction, actual, reason, run=None, result=None, source=None):
    source_run, source_result = source or (None, None)
    return (
        f"- Lane {lane} | tested tree {tree} | {prediction} | actual {actual} | {reason}"
        f" | current {identity_link(run, result)} | prior {identity_link(source_run, source_result)}"
    )


def observe(envelope, env, started):
    lane, tree, run, actual = "unavailable", "unavailable", None, "unavailable"
    results = {}
    stage = "invalid_observer"
    try:
        trusted_main(env)
        repository(envelope["repository"], owner=True)
        event = env["GITHUB_EVENT_NAME"]
        stage = "invalid_event"
        if event == "workflow_run":
            run = completion(envelope)
            lanes = ("26", "27") if run["event"] == "pull_request" else ("27",)
            actual = {"failure": "failure", "cancelled": "cancelled"}.get(
                run.get("conclusion"), "unavailable"
            )
            stage = "unsuccessful_current_run"
            match(run, SUCCESS, stage)
            resolve = lambda: completed_target(run)
            cutoff = timestamp(run["created_at"])
        elif event == "workflow_dispatch":
            resolve = lambda: manual_target(envelope, env)
            cutoff = started
            lanes = ("26", "27")
        else:
            raise Ignored("unrelated_event")

        stage = "invalid_current_target"
        target = resolve()
        _, _, commit, base, head, changed = target
        stage = "invalid_current_policy"
        with _without_tokens():
            tree = evidence.identity(commit)["tree"]
        require(git_id(tree), "current_tree")
        if run is not None:
            stage = "invalid_current_proof"
            job_ids = set()
            for lane in lanes:
                verified = proof(run, lane, commit, base, head)
                job = verified["job_id"]
                require(verified["commit"] == commit and verified["tree"] == tree
                        and positive(job) and job not in job_ids, "current_proof_identity")
                results[lane] = verified
                job_ids.add(job)
            actual = "success"

        candidates = {
            selected_lane: None if changed else source_match(selected_lane, tree, cutoff, run)
            for selected_lane in lanes
        }
        stage = "invalid_final_identity"
        comparisons = []
        rejected = False
        for lane, selected in candidates.items():
            result = results.get(lane)
            if selected is not None:
                try:
                    refresh_run(selected[0])
                except DATA_ERRORS:
                    selected = None
            prediction, reason = "Fresh", "policy_changed" if changed else "no_verified_source"
            if selected is not None:
                prior = selected[1]
                if result is None:
                    prediction, reason = "Reuse", "current_result_and_images_unavailable"
                elif result["cases"] == prior["cases"] and result["images"] == prior["images"]:
                    prediction, reason = "Reuse", "verified_match"
                else:
                    prediction, reason = "Reject", "result_mismatch"
                    rejected = True
            comparisons.append(summary(lane, tree, prediction, actual, reason, run, result, selected))

        if run is not None:
            refresh_run(run)
            require(latest(run), "latest_run_changed")
        require(resolve() == target, "target_changed")
        trusted_main(env)
        return int(rejected), comparisons
    except Ignored as error:
        return 0, [f"- Ignored | {error}"]
    except DATA_ERRORS:
        return 1, [summary(lane, tree if git_id(tree) else "unavailable",
                           "Reject", actual, stage, run, results.get(lane))]


def main():
    started = datetime.now(timezone.utc)
    try:
        envelope = decode(read_limited(Path(os.environ["GITHUB_EVENT_PATH"]), 8 * MIB))
        status, lines = observe(envelope, dict(os.environ), started)
    except DATA_ERRORS:
        status, lines = 1, ["- Reject | invalid_event_data"]
    for line in lines:
        print(line)
    if "GITHUB_STEP_SUMMARY" in os.environ:
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
            stream.write("\n".join(lines) + "\n")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
