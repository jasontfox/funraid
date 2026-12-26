"""Observe verified hosted simulator coverage from protected main."""

import subprocess
from urllib.parse import quote

import evidence
from shadow_proof import _without_tokens, api, fetch, proof
from verify_evidence import (
    OWNER_ID, REPOSITORY_ID, SUCCESS, WORKFLOW_IDS, git_id, match,
    merge_parents, positive, require, timestamp,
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


def run_identity(run, *, actor_ids=False):
    match(run, {"workflow_id": WORKFLOW_ID, "path": WORKFLOW_PATH}, "workflow")
    repository(run["repository"], owner=True)
    repository(run["head_repository"])
    for field in ("actor", "triggering_actor"):
        match(run[field], {"login": OWNER}, "run_actor")
        if actor_ids:
            match(run[field], {"id": OWNER_ID}, "run_actor")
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
    return run["event"] == "pull_request"


def completion(envelope):
    match(envelope, {"action": "completed"}, "event_action")
    repository(envelope["repository"], owner=True)
    event = envelope["workflow_run"]
    if event["workflow_id"] != WORKFLOW_ID or not eligible_event(event, "27"):
        raise Ignored("unrelated_completion")
    require(event["status"] == "completed", "event_status")
    run_identity(event, actor_ids=True)
    run = api(f"actions/runs/{event['id']}")
    run_identity(run, actor_ids=True)
    match(run, {key: event[key] for key in (
        "id", "head_sha", "head_branch", "workflow_id", "path", "event",
    )}, "event_run")
    if run["run_attempt"] > event["run_attempt"]:
        raise Ignored("superseded_attempt")
    match(run, {key: event[key] for key in RUN_FIELDS if key != "updated_at"}, "event_run")
    if not latest(run):
        raise Ignored("superseded_completion")
    return run


def policy_review(record, head):
    body = record["body"]
    require(isinstance(body, str), "policy_review")
    notes = [line for line in body.splitlines() if line.startswith("CI policy reviewed")]
    require(notes == [f"CI policy reviewed: {head}"], "policy_review")


def pull_identity(records, base, head, branch):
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
    require(head_ref == branch, "pull_branch")
    require(branch_tip(head_ref) == head, "pull_head_changed")
    return number, head_ref, record["base"]["sha"], head


def pull_merge(number, base_sha, head):
    commit = fetch(f"refs/pull/{number}/merge")
    with _without_tokens():
        require(git_id(commit) and base_sha != head
                and merge_parents(commit) == [commit, base_sha, head], "pull_merge")
    return commit


def pull_target(records, base, head, branch):
    number, head_ref, base_sha, head = pull_identity(records, base, head, branch)
    commit = pull_merge(number, base_sha, head)
    with _without_tokens():
        changed = not evidence.same_policy(base_sha, commit)
    if changed:
        policy_review(records[0], head)
    return number, head_ref, commit, base_sha, head, changed


def source_match(lane, tree, cutoff, current, runs=None):
    try:
        if runs is None:
            runs = workflow_runs("status=success")
    except DATA_ERRORS:
        return None
    for run in runs:
        try:
            run_identity(run)
            match(run, SUCCESS, "source_attempt")
            if (not eligible_event(run, lane)
                    or (current and run["id"] == current["id"])
                    or timestamp(run["updated_at"]) >= cutoff):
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
