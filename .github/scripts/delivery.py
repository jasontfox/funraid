"""Select, verify and authorize a rehearsed Internal TestFlight dispatch."""

from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory
import unicodedata
import zipfile
import zlib

import ci_gate as gate
import ci_shadow as shadow
import evidence
import shadow_proof as acquisition
import verify_evidence as verifier
from verify_evidence import JOB_NAMES, MIB, SUCCESS, match, require, timestamp

DISPATCH = "workflow_dispatch"
REF = "refs/heads/main"
UPLOAD_STEP = "Upload rehearsal evidence"
UPLOAD_ACTION = "Run actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02"
ENVIRONMENT_JOBS = ("Upload internal TestFlight build", "Confirm internal TestFlight build")
BUILD_OFFSET = 1000
BUILD_FLOOR = 1079
VERSION = re.compile(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}")
INPUT_KEYS = ("commit", "version", "source_run", "dry_run", "dry_run_id")


def inputs(env):
    supplied = {key: env[key.upper()] for key in INPUT_KEYS}
    require(verifier.git_id(supplied["commit"]) and VERSION.fullmatch(supplied["version"]),
            "dispatch_identity")
    require(supplied["dry_run"] in ("true", "false"), "dispatch_mode")
    for key in ("source_run", "dry_run_id"):
        require(not supplied[key] or re.fullmatch(gate.DECIMAL, supplied[key]), "dispatch_id")
    require((supplied["dry_run"] == "true") == (supplied["dry_run_id"] == ""), "rehearsal_id")
    event = verifier.decode(verifier.read_limited(Path(env["GITHUB_EVENT_PATH"]), MIB))
    received = event["inputs"]
    require(type(received) is dict and received.keys() <= supplied.keys(), "event_inputs")
    received = {**{"source_run": "", "dry_run_id": ""}, **received}
    match(received, supplied, "event_inputs")
    return supplied


def dispatch_run(run, commit):
    shadow.run_identity(run)
    match(run, {"event": DISPATCH, "head_branch": "main", "head_sha": commit},
          "dispatch_run")


def regular_blob(commit, path, limit):
    entry = evidence._git("ls-tree", "-z", commit, "--", path)
    hit = re.fullmatch(rb"100644 blob ([0-9a-f]{40})\t" + re.escape(path.encode()) + b"\0", entry)
    require(hit is not None, "ordinary_blob")
    blob = hit[1].decode("ascii")
    require(int(evidence._git("cat-file", "-s", blob)) <= limit, "blob_size")
    return evidence._git("cat-file", "blob", blob)


def notes_text(raw):
    require(len(raw) <= 16000, "notes_size")
    text = raw.decode("utf-8")
    require(len(text) <= 4000 and bool(text.strip()), "notes_length")
    require(all(char == "\n" or unicodedata.category(char) not in ("Cc", "Zl", "Zp")
                for char in text), "notes_control")
    return text[:-1] if text.endswith("\n") else text


def target(run, supplied, env):
    commit, version = supplied["commit"], supplied["version"]
    dispatch_run(run, commit)
    match(env, {
        "GITHUB_REF": REF, "GITHUB_REF_PROTECTED": "true",
        "GITHUB_WORKFLOW_REF": f"{shadow.REPOSITORY}/{shadow.WORKFLOW_PATH}@{REF}",
        "GITHUB_WORKFLOW_SHA": commit,
    }, "dispatch_ref")
    gate.checkout(env, commit)
    main = shadow.branch_tip("main")
    require(main == commit, "main_tip")

    tag = "v" + version
    ref = acquisition.api(f"git/ref/tags/{tag}")
    match(ref, {"ref": f"refs/tags/{tag}"}, "tag_ref")
    tag_object = ref["object"]["sha"]
    require(verifier.git_id(tag_object), "tag_id")
    match(ref["object"], {"type": "tag"}, "annotated_tag")
    annotated = acquisition.api(f"git/tags/{tag_object}")
    match(annotated, {"sha": tag_object, "tag": tag}, "tag_identity")
    match(annotated["object"], {"type": "commit", "sha": commit}, "direct_tag_target")

    with acquisition._without_tokens():
        local = f"refs/tags/{tag}"
        require(evidence._object_id(evidence._git("rev-parse", "--verify", local)) == tag_object
                and evidence._git("cat-file", "-t", tag_object) == b"tag\n"
                and evidence._object_id(evidence._git("rev-parse", "--verify", local + "^{}")) == commit,
                "local_tag")
        project = regular_blob(commit, evidence.PROJECT.decode("ascii"), MIB)
        assignment = re.compile(rb"^[ \t]*MARKETING_VERSION[ \t]*=[ \t]*([^; \t]+)[ \t]*;[ \t]*\r?$",
                                re.MULTILINE)
        require(assignment.findall(project) == [version.encode("ascii")] * 2
                and len(re.findall(rb"\bMARKETING_VERSION\b", project)) == 2, "app_version")
        raw = regular_blob(commit, f"release-notes/{version}.md", 16000)
        notes_text(raw)
        identity = evidence.identity(commit)

    return main, {
        "commit": commit, "version": version, "source_run": supplied["source_run"],
        "tag_object": tag_object, "tree": identity["tree"],
        "policy_sha256": identity["policy_sha256"], "notes_sha256": hashlib.sha256(raw).hexdigest(),
    }


def current_again(run, expected, supplied, env):
    current = gate.active(env)
    fields = (*shadow.RUN_FIELDS, "run_number")
    match(current, {key: run[key] for key in fields if key != "updated_at"}, "active_run_changed")
    require(target(current, supplied, env) == expected, "dispatch_target_changed")


def by_id(run_id):
    run = acquisition.api(f"actions/runs/{run_id}")
    match(run, {"id": run_id, **SUCCESS}, "completed_run")
    shadow.run_identity(run)
    return run


def source(run_id, dependent):
    require(run_id != dependent["id"], "self_source")
    run = by_id(run_id)
    require(shadow.eligible_event(run, "27")
            and timestamp(run["updated_at"]) < timestamp(dependent["created_at"]), "source_event")
    return run


def reference(run, result):
    value = f"{run['id']}.{run['run_attempt']}.{result['job_id']}"
    require(re.fullmatch(gate.REUSE, value), "source_reference")
    return value


def proof_for(run, lane, tree, *, commit=None):
    result = acquisition.proof(run, lane) if commit is None else acquisition.proof(run, lane, commit)
    match(result, {"tree": tree}, "source_tree")
    require(verifier.positive(result["job_id"]), "source_job")
    return result


def prior_proof(lane, decision, dependent, tree, requested):
    run_id, attempt, job_id = map(int, decision.split("."))
    require(not requested or str(run_id) == requested, "requested_source")
    prior = source(run_id, dependent)
    match(prior, {"run_attempt": attempt}, "source_attempt")
    result = proof_for(prior, lane, tree)
    match(result, {"job_id": job_id}, "source_job")
    return prior, result


def skipped(job):
    match(job, {"status": "completed", "conclusion": "skipped", "steps": []}, "skipped_job")
    runner = job["runner_id"]
    require(runner is None or type(runner) is int and runner == 0, "skipped_runner")


def rehearsal_jobs(run):
    verified = gate.jobs(run, completed=True)
    path = f"actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs?per_page=100"
    response = acquisition.api(path)
    records = response["jobs"]
    require(type(records) is list and len(records) == len(verified) + len(ENVIRONMENT_JOBS),
            "rehearsal_jobs")
    match(response, {"total_count": len(records)}, "rehearsal_jobs")
    ids = {job["id"] for job in verified.values()}
    for name in ENVIRONMENT_JOBS:
        candidates = [record for record in records if record["name"] == name]
        require(len(candidates) == 1, "environment_job")
        job = candidates[0]
        require(verifier.positive(job["id"]) and job["id"] not in ids, "environment_job_id")
        ids.add(job["id"])
        match(job, {"run_id": run["id"], "run_attempt": run["run_attempt"],
                    "head_sha": run["head_sha"]}, "environment_job_identity")
        skipped(job)
    require(all(job in records for job in verified.values()), "rehearsal_jobs_changed")
    return verified


def rehearsal_record(run, job, now):
    start, end = timestamp(job["started_at"]), timestamp(job["completed_at"])
    require(timestamp(run["created_at"]) <= start <= end <= timestamp(run["updated_at"])
            and end <= now + verifier.CLOCK_SKEW, "gate_timing")
    steps = job["steps"]
    require(type(steps) is list, "gate_steps")
    candidates = [step for step in steps if step["name"] == UPLOAD_STEP]
    require(len(candidates) == 1, "rehearsal_upload_step")
    step = candidates[0]
    match(step, SUCCESS, "rehearsal_upload_step")
    upload = timestamp(step["started_at"]), timestamp(step["completed_at"])
    require(start <= upload[0] <= upload[1] <= end, "rehearsal_upload_timing")

    response = acquisition.api(f"actions/runs/{run['id']}/artifacts?per_page=100")
    artifacts = response["artifacts"]
    require(type(artifacts) is list and len(artifacts) <= 100, "rehearsal_artifacts")
    match(response, {"total_count": len(artifacts)}, "rehearsal_artifacts")
    name = f"dry-proof-{run['run_attempt']}"
    artifact, digest = verifier.verify_artifact(artifacts, name, run, (start, end), now, 7)
    created = timestamp(artifact["created_at"])
    require(now < created + timedelta(days=7) and artifact["size_in_bytes"] <= MIB
            and upload[0] - verifier.CLOCK_SKEW <= created <= upload[1] + verifier.CLOCK_SKEW,
            "rehearsal_artifact_window")
    lines = verifier.log_lines(acquisition._download(f"actions/jobs/{job['id']}/logs", 8 * MIB))
    messages = verifier.step_log(lines, upload)
    require(messages.count("##[group]" + UPLOAD_ACTION) + messages.count(UPLOAD_ACTION) == 1,
            "rehearsal_upload_action")
    verifier.verify_upload(lines, upload, name, digest, artifact)
    with TemporaryDirectory(prefix="ci-rehearsal-") as temporary:
        path = Path(temporary) / "dry.zip"
        path.write_bytes(acquisition._download(f"actions/artifacts/{artifact['id']}/zip", MIB))
        files = verifier.read_archive(path, {"dry.json"}, MIB, artifact, digest)
    return verifier.decode(files["dry.json"])


def record_fields(run, identity):
    return {"schema": 1, "dry_run": True, "run_id": run["id"],
            "attempt": run["run_attempt"], **identity}


def rehearsal(live, supplied, identity):
    dry_id = int(supplied["dry_run_id"])
    require(dry_id != live["id"], "rehearsal_self_reference")
    dry = by_id(dry_id)
    dispatch_run(dry, identity["commit"])
    require(timestamp(dry["updated_at"]) < timestamp(live["created_at"]), "rehearsal_order")
    jobs = rehearsal_jobs(dry)
    record = rehearsal_record(dry, jobs[gate.GATE], datetime.now(timezone.utc))
    expected = record_fields(dry, identity)
    require(type(record) is dict and record.keys() == expected.keys() | {"lane26", "lane27"},
            "rehearsal_record_fields")
    match(record, expected, "rehearsal_record_identity")
    decisions, proofs = {}, {}
    for lane in gate.LANES:
        decision = record[f"lane{lane}"]
        require(type(decision) is str and re.fullmatch(gate.REUSE, decision), "rehearsal_proof_id")
        dry_job = jobs[JOB_NAMES[lane]]
        run_id, attempt, job_id = map(int, decision.split("."))
        if run_id == dry_id:
            require(not supplied["source_run"], "explicit_source_fresh")
            match(dry, {"run_attempt": attempt}, "rehearsal_proof_attempt")
            match(dry_job, {"id": job_id, **SUCCESS}, "rehearsal_simulator_job")
            result = proof_for(dry, lane, identity["tree"], commit=identity["commit"])
            match(result, {"commit": identity["commit"], "job_id": job_id}, "rehearsal_simulator_proof")
            proofs[lane] = (dry, result)
        else:
            skipped(dry_job)
            proofs[lane] = prior_proof(lane, decision, dry, identity["tree"], supplied["source_run"])
        decisions[lane] = decision
    require(rehearsal_jobs(dry) == jobs, "rehearsal_jobs_changed")
    shadow.refresh_run(dry)
    return decisions, proofs


def dry_select(run, supplied, tree):
    if not supplied["source_run"]:
        decisions, lines = gate.selection(run, tree, changed=False)
        return decisions, lines
    original = source(int(supplied["source_run"]), run)
    decisions, lines = {}, []
    for lane in gate.LANES:
        result = proof_for(original, lane, tree)
        decisions[lane] = reference(original, result)
        lines.append(shadow.summary(lane, tree, "Reuse", "pending", "verified_source",
                                    run, source=(original, result)))
    shadow.refresh_run(original)
    return decisions, lines


def verify_simulators(run, supplied, identity, decisions, jobs, proofs):
    for lane in gate.LANES:
        decision, job = decisions[lane], jobs[JOB_NAMES[lane]]
        if decision == "fresh":
            require(supplied["dry_run"] == "true" and not supplied["source_run"], "fresh_dispatch")
            result = gate.fresh(run, lane, job, identity["commit"], None, None, identity["tree"],
                                (run["id"], run["run_attempt"]))
            proofs[lane] = (run, result)
        else:
            skipped(job)
            if supplied["dry_run"] == "true":
                proofs[lane] = prior_proof(lane, decision, run, identity["tree"], supplied["source_run"])


def execute(operation, env):
    supplied = inputs(env)
    run = gate.active(env)
    resolved = target(run, supplied, env)
    _, identity = resolved
    is_dry = supplied["dry_run"] == "true"
    if operation == "confirm":
        require(not is_dry, "confirmation_mode")
        current_again(run, resolved, supplied, env)
        return ["- Verified delivery target for TestFlight confirmation"]
    if operation == "guard":
        require(not is_dry and env["UPLOAD_ENABLED"] == "true", "upload_disabled")
        number = env["GITHUB_RUN_NUMBER"]
        require(re.fullmatch(gate.DECIMAL, number), "build_number")
        match(run, {"run_number": int(number)}, "run_number")
        require(BUILD_OFFSET + int(number) > BUILD_FLOOR, "build_floor")

    decisions, proofs, lines = {}, {}, []
    if not is_dry:
        decisions, proofs = rehearsal(run, supplied, identity)
    if operation == "select":
        if is_dry:
            decisions, lines = dry_select(run, supplied, identity["tree"])
    else:
        selected = {lane: env[f"LANE{lane}"] for lane in gate.LANES}
        require(all(gate.DECISION.fullmatch(value) for value in selected.values()), "lane_decisions")
        if is_dry:
            decisions = selected
        else:
            require(decisions == selected, "live_selection")
        jobs = gate.jobs(run, completed=operation == "guard")
        verify_simulators(run, supplied, identity, decisions, jobs, proofs)
        require(gate.jobs(run, completed=operation == "guard") == jobs, "jobs_changed")

    for original, _ in proofs.values():
        if original["id"] != run["id"]:
            shadow.refresh_run(original)
    current_again(run, resolved, supplied, env)

    if operation == "select":
        with open(env["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
            for lane in gate.LANES:
                output.write(f"lane{lane}={decisions[lane]}\n")
    if operation == "gate" and is_dry:
        record = record_fields(run, identity)
        record.update({f"lane{lane}": reference(*proofs[lane]) for lane in gate.LANES})
        with (Path(env["RUNNER_TEMP"]) / "dry.json").open("x", encoding="utf-8") as output:
            json.dump(record, output, separators=(",", ":"))
            output.write("\n")
        lines.append(f"- Rehearsal ID {run['id']} | {shadow.identity_link(run, None)}")
    for lane, (original, result) in proofs.items():
        lines.append(f"- Lane {lane} | verified simulator proof {shadow.identity_link(original, result)}")
    if operation == "guard":
        lines.append(f"- Verified delivery evidence for build {BUILD_OFFSET + int(number)}")
    return lines


def main():
    env = dict(os.environ)
    status, lines = 1, ["- Reject | invalid_delivery_command"]
    if len(sys.argv) == 2 and sys.argv[1] in ("select", "gate", "guard", "confirm"):
        operation = sys.argv[1]
        try:
            lines = execute(operation, env)
            status = 0
        except (*shadow.DATA_ERRORS, AttributeError, EOFError, RuntimeError, zipfile.BadZipFile,
                zlib.error):
            lines = [f"- Reject | delivery_{operation}_rejected"]
    try:
        if "GITHUB_STEP_SUMMARY" in env:
            with open(env["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as output:
                output.write("\n".join(lines) + "\n")
    except OSError:
        status, lines = 1, ["- Reject | delivery_summary_unavailable"]
    print("\n".join(lines))
    return status


if __name__ == "__main__":
    raise SystemExit(main())
