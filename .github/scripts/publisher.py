"""Publish the protected simulator decision on an attributable PR head."""

import os
from pathlib import Path
import re
from urllib.parse import quote

import ci_gate
import ci_shadow as shadow
import evidence
from shadow_proof import _read, _without_tokens
from verify_evidence import MIB, SUCCESS, decode, git_id, match, positive, read_limited, require, timestamp

CONTEXT = "Funraid / protected simulator"
DESCRIPTIONS = {
    "success": "Simulator coverage verified",
    "failure": "Simulator coverage rejected",
}
RUN_ID = re.compile(r"[1-9][0-9]{0,18}")


def unambiguous_history(query, number, branch, head, started):
    records = shadow.api(f"pulls?state=all&head={query}&per_page=100")
    require(type(records) is list and len(records) < 100, "pull_history")
    current = [record for record in records if record["number"] == number]
    require(len(current) == 1, "pull_history_current")
    match(current[0], {"state": "open"}, "pull_history_current")
    match(current[0]["head"], {"sha": head, "ref": branch}, "pull_history_current")
    for record in records:
        if record["number"] == number:
            continue
        match(record["head"], {"ref": branch}, "pull_history_branch")
        require(git_id(record["head"]["sha"]), "pull_history_head")
        if record["head"]["sha"] != head or timestamp(record["created_at"]) > started:
            continue
        match(record, {"state": "closed"}, "pull_history_overlap")
        require(timestamp(record["closed_at"]) < started, "pull_history_overlap")


def current_pull(run, event_run, main):
    branch, head = run["head_branch"], run["head_sha"]
    query = quote(f"{shadow.OWNER}:{branch}", safe="")
    records = shadow.api(f"pulls?state=open&head={query}&per_page=100")
    identity = shadow.pull_identity(records, "main", head, branch)
    require(identity[2] == main, "protected_base")
    started = timestamp(run["created_at"])
    require(timestamp(records[0]["created_at"]) <= started, "pull_created_after_run")
    for source in (run, event_run):
        ci_gate.association(source, identity[0])
    if not (run.get("pull_requests") or event_run.get("pull_requests")):
        unambiguous_history(query, identity[0], branch, head, started)
    return records[0], identity


def workflow_blob(commit):
    path = shadow.WORKFLOW_PATH.encode("ascii")
    with _without_tokens():
        entry = evidence._git("ls-tree", "-z", commit, "--", shadow.WORKFLOW_PATH)
    blob = re.fullmatch(rb"(100644|100755) blob ([0-9a-f]{40})\t" + re.escape(path) + rb"\x00", entry)
    require(blob is not None, "workflow_blob")
    return blob.groups()


def candidate(record, identity, original_blob):
    number, _, base, head = identity
    merge = shadow.pull_merge(number, base, head)
    blob = workflow_blob(merge)
    with _without_tokens():
        changed = not evidence.same_policy(base, merge)
    require(blob == original_blob or changed, "workflow_policy")
    if changed:
        shadow.policy_review(record, head)
    return merge, blob


def write_status(head, state, run_id):
    require(git_id(head) and RUN_ID.fullmatch(run_id), "status_target")
    fields = {
        "state": state,
        "description": DESCRIPTIONS[state],
        "context": CONTEXT,
        "target_url": f"{shadow.LINK}/{run_id}",
    }
    command = ["gh", "api", "--hostname", "github.com", "--method", "POST",
               f"repos/{shadow.REPOSITORY}/statuses/{head}"]
    for key, value in fields.items():
        command.extend(("--raw-field", f"{key}={value}"))
    response = decode(_read(command, MIB))
    match(response, fields, "status_response")
    require(positive(response["id"]), "status_id")


def publish(envelope, env):
    try:
        if env["GITHUB_EVENT_NAME"] != "workflow_run":
            raise shadow.Ignored
        main = shadow.trusted_main(env)
        workflow_ref = f"{shadow.REPOSITORY}/.github/workflows/ci-shadow.yml@refs/heads/main"
        match(env, {"GITHUB_WORKFLOW_SHA": main, "GITHUB_WORKFLOW_REF": workflow_ref},
              "publisher_workflow")
        run_id = env["GITHUB_RUN_ID"]
        require(RUN_ID.fullmatch(run_id), "publisher_run")
        run = shadow.completion(envelope)
        event_run = envelope["workflow_run"]
        record, identity = current_pull(run, event_run, main)
        original_blob = workflow_blob(main)

        state, lines = "failure", ["- Simulator coverage rejected"]
        tested = None
        verified_sources = []
        try:
            match(run, SUCCESS, "completed_run")
            tested = candidate(record, identity, original_blob)
            lines = ci_gate.observe(run, sources=verified_sources)
            state = "success"
        except shadow.DATA_ERRORS:
            pass

        fresh = shadow.completion(envelope)
        match(fresh, {field: run[field] for field in shadow.RUN_FIELDS}, "run_changed")
        record, current = current_pull(fresh, event_run, main)
        require(current == identity, "pull_changed")
        if state == "success":
            require(candidate(record, current, original_blob) == tested, "merge_changed")
            for source in verified_sources:
                shadow.refresh_run(source)
        require(shadow.trusted_main(env) == main, "main_changed")
    except shadow.Ignored:
        return 0, ["- Ignored unrelated or superseded completion"]
    except shadow.DATA_ERRORS:
        return 1, ["- Unable to establish current publisher identity"]

    try:
        write_status(identity[3], state, run_id)
    except shadow.DATA_ERRORS:
        return 1, ["- Unable to publish protected simulator status"]
    return (0 if state == "success" else 1), lines


def main():
    env = dict(os.environ)
    try:
        envelope = decode(read_limited(Path(env["GITHUB_EVENT_PATH"]), 8 * MIB))
        status, lines = publish(envelope, env)
        if "GITHUB_STEP_SUMMARY" in env:
            with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
                stream.write("\n".join(lines) + "\n")
    except shadow.DATA_ERRORS:
        status, lines = 1, ["- Unable to process protected simulator completion"]
    print("\n".join(lines))
    return status


if __name__ == "__main__":
    raise SystemExit(main())
