"""Check one hosted simulator result against privately acquired GitHub records."""

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
import math
from pathlib import Path
import re
import stat
import subprocess
import sys
import zipfile
import zlib

import evidence


REPOSITORY_ID = 1485204703
OWNER_ID = 4161622
CHECKOUT = "Run actions/checkout@df4cb1c069e1874edd31b4311f1884172cec0e10"
CHECK_FIXTURES = "Check evidence fixtures"
UPLOAD_EVIDENCE = "Upload simulator evidence"
UPLOAD_IMAGES = "Upload action button screenshots"
WORKFLOW_IDS = {"26": 456963401, "27": 456963401}
JOB_NAMES = {"26": "Integrated iOS 26 simulator tests", "27": "iOS simulator tests"}
RUNNER_LABELS = {"26": "macos-26", "27": "xcode-27"}
LANE_STEPS = {
    "26": (
        "Select an iOS 26 iPhone",
        "Run Docker and action button tests",
        "Export action button screenshots",
        UPLOAD_IMAGES,
        "Run the full Funraid scheme",
    ),
    "27": ("Test Funraid on iOS 27.2",),
}
MIB = 1024 * 1024
CLOCK_SKEW = timedelta(seconds=5)
GIT_ID = re.compile(r"[0-9a-f]{40}")
TIMESTAMP = r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?Z"
LOG_LINE = re.compile(rf"({TIMESTAMP}) (.*)")
CHECKOUT_COMMAND = re.compile(r"\[command\]/[^\s]+/git log -1 --format=%H")
UPLOAD_DIGEST = re.compile(r"SHA256 digest of uploaded artifact zip is ([0-9a-f]{64})")
SUCCESS = {"status": "completed", "conclusion": "success"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def match(record, fields, message):
    require(isinstance(record, dict), message)
    for key, value in fields.items():
        require(type(record.get(key)) is type(value) and record[key] == value, message)


def positive(value):
    return type(value) is int and value > 0


def git_id(value):
    return isinstance(value, str) and GIT_ID.fullmatch(value) is not None


def timestamp(value):
    require(isinstance(value, str) and re.fullmatch(TIMESTAMP, value), "invalid timestamp")
    whole, dot, fraction = value[:-1].partition(".")
    if dot:
        whole += "." + fraction[:6].ljust(6, "0")
    return datetime.fromisoformat(whole + "+00:00")


def read_limited(path, limit):
    with path.open("rb") as stream:
        data = stream.read(limit + 1)
    require(len(data) <= limit, "input exceeds size limit")
    return data


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate JSON key")
        result[key] = value
    return result


def finite_float(value):
    result = float(value)
    require(math.isfinite(result), "nonfinite JSON value")
    return result


def reject_constant(_value):
    raise ValueError("invalid JSON constant")


def decode(data):
    return json.loads(
        data.decode("utf-8"), object_pairs_hook=unique_object,
        parse_float=finite_float, parse_constant=reject_constant,
    )


def records(directory, key):
    response = decode(read_limited(directory / f"{key}.json", 8 * MIB))
    result = response[key]
    require(type(result) is list and all(isinstance(item, dict) for item in result),
            "invalid GitHub records")
    match(response, {"total_count": len(result)}, "incomplete GitHub records")
    return result


def merge_parents(commit):
    return subprocess.check_output(
        ["git", "--no-replace-objects", "rev-list", "--parents", "-1", commit],
        cwd=Path(__file__).resolve().parents[2], stderr=subprocess.DEVNULL,
        text=True,
    ).split()


def verify_run_metadata(run, lane, commit, *, current=None):
    match(run, {
        "workflow_id": WORKFLOW_IDS[lane],
        "path": evidence.WORKFLOWS[lane],
    }, "unexpected workflow run")
    require(run["event"] in evidence.EVENTS[lane], "unexpected workflow event")
    require(positive(run["id"]) and positive(run["run_attempt"]), "invalid run identity")
    if current is None:
        match(run, SUCCESS, "unexpected workflow run")
    else:
        require(type(current) is tuple and len(current) == 2 and all(map(positive, current))
                and current == (run["id"], run["run_attempt"]) and git_id(commit),
                "invalid current proof identity")
        require("conclusion" in run, "missing workflow conclusion")
        match(run, {"status": "in_progress", "conclusion": None}, "unexpected workflow run")


def verify_run(run, lane, commit, base, head, *, current=None):
    verify_run_metadata(run, lane, commit, current=current)
    match(run["repository"], {"id": REPOSITORY_ID}, "unexpected repository")
    match(run["repository"]["owner"], {"id": OWNER_ID}, "unexpected owner")
    match(run["head_repository"], {"id": REPOSITORY_ID}, "unexpected head repository")
    for field in ("actor", "triggering_actor"):
        match(run[field], {"login": "jasontfox"}, "unexpected workflow actor")

    if run["event"] == "pull_request":
        require(git_id(base) and git_id(head) and base != head, "invalid PR parents")
        match(run, {"head_sha": head}, "unexpected PR head")
        require(merge_parents(commit) == [commit, base, head], "unexpected PR merge parents")
    else:
        require(git_id(commit), "invalid branch SHA")
        require(base is None and head is None, "PR parents supplied for a non-PR event")
        match(run, {"head_branch": "main", "head_sha": commit}, "unexpected branch SHA")


def verify_reviewed_run(run, commit, base, head, current, reviewed_commit):
    require(current is None and run["event"] == "pull_request" and git_id(commit)
            and reviewed_commit == commit and git_id(base) and git_id(head) and base != head,
            "reviewed proof requires an exact completed PR merge")
    match(run, SUCCESS, "unexpected reviewed workflow run")


def step_names(lane):
    return (CHECKOUT, CHECK_FIXTURES, *LANE_STEPS[lane], "Record simulator evidence", UPLOAD_EVIDENCE)


def verify_job(jobs, run, lane, now):
    job_name = JOB_NAMES[lane]
    matches = [job for job in jobs if job.get("name") == job_name]
    require(len(matches) == 1, "missing or ambiguous simulator job")
    job = matches[0]
    match(job, {
        **SUCCESS, "run_id": run["id"], "run_attempt": run["run_attempt"],
        "head_sha": run["head_sha"], "runner_group_name": "GitHub Actions",
        "labels": [RUNNER_LABELS[lane]],
    }, "unexpected hosted job")
    require(positive(job["id"]) and positive(job["runner_id"]), "invalid hosted job identity")
    start, end = timestamp(job["started_at"]), timestamp(job["completed_at"])
    require(start <= end <= now + CLOCK_SKEW, "invalid job timing")

    steps = job["steps"]
    require(type(steps) is list, "invalid job steps")
    required = step_names(lane)
    intervals = {}
    prior_number = 0
    prior_end = start
    for step in steps:
        number = step["number"]
        require(positive(number) and number > prior_number, "invalid job step order")
        prior_number = number
        name = step["name"]
        if name not in required:
            continue
        match(step, SUCCESS, "unsuccessful required job step")
        step_start = timestamp(step["started_at"])
        step_end = timestamp(step["completed_at"])
        require(name not in intervals and prior_end <= step_start <= step_end <= end,
                "duplicate or out-of-order job step")
        intervals[name] = (step_start, step_end)
        prior_end = step_end
    require(tuple(intervals) == required, "missing or out-of-order job steps")
    return start, end, intervals


def log_lines(data):
    result = []
    for line in data.decode("utf-8").split("\n"):
        hit = LOG_LINE.fullmatch(line.rstrip("\r"))
        if hit:
            result.append((timestamp(hit[1]), hit[2]))
        elif line.strip():
            # Preserve adjacency for checkout output even with an unparseable line.
            result.append((None, ""))
    return result


def step_log(lines, interval):
    start, end = interval
    return [message if at is not None and start - CLOCK_SKEW <= at <= end + CLOCK_SKEW
            else "" for at, message in lines]


def verify_checkout(lines, interval, commit):
    messages = step_log(lines, interval)
    outputs = [messages[index + 1] for index, message in enumerate(messages[:-1])
               if CHECKOUT_COMMAND.fullmatch(message)]
    require(outputs == [commit], "checkout log does not identify the tested commit")


def verify_upload(lines, interval, name, digest, artifact):
    messages = step_log(lines, interval)
    upload = re.compile(
        rf"Artifact {re.escape(name)} has been successfully uploaded! "
        r"Final size is ([1-9][0-9]*) bytes\. Artifact ID is ([1-9][0-9]*)"
    )
    finishes = [(index, hit[1], hit[2]) for index, message in enumerate(messages)
                if (hit := upload.fullmatch(message))]
    require(len(finishes) == 1, "missing or ambiguous artifact upload")
    finish, size, artifact_id = finishes[0]
    digests = [(index, hit[1]) for index, message in enumerate(messages)
               if (hit := UPLOAD_DIGEST.fullmatch(message))]
    # Adjacent steps may overlap the timing tolerance. Match the nearest preceding
    # digest and reject repeated matches for the same digest in this window.
    preceding = [(index, value) for index, value in digests if index < finish]
    require(
        preceding and preceding[-1][1] == digest
        and sum(value == digest for _, value in digests) == 1
        and size == str(artifact["size_in_bytes"]) and artifact_id == str(artifact["id"]),
        "artifact upload does not match GitHub metadata",
    )


def verify_artifact(artifacts, name, run, job_interval, now, days):
    matches = [artifact for artifact in artifacts if artifact.get("name") == name]
    require(len(matches) == 1, "missing or ambiguous artifact")
    artifact = matches[0]
    require(positive(artifact["id"]) and positive(artifact["size_in_bytes"]), "invalid artifact")
    match(artifact, {"expired": False}, "expired artifact")
    match(artifact["workflow_run"], {
        "id": run["id"], "repository_id": REPOSITORY_ID,
        "head_repository_id": REPOSITORY_ID, "head_sha": run["head_sha"],
    }, "unexpected artifact run")
    created, expires = timestamp(artifact["created_at"]), timestamp(artifact["expires_at"])
    start, end = job_interval
    require(start - CLOCK_SKEW <= created <= end + CLOCK_SKEW
            and now - timedelta(days=days) <= created <= now + CLOCK_SKEW
            and created < expires and now < expires, "artifact is outside its validity window")
    digest = artifact["digest"]
    require(isinstance(digest, str) and re.fullmatch(r"sha256:[0-9a-f]{64}", digest),
            "invalid artifact digest")
    return artifact, digest[7:]


def read_archive(path, names, limit, artifact, digest):
    data = read_limited(path, limit)
    require(len(data) == artifact["size_in_bytes"] and hashlib.sha256(data).hexdigest() == digest,
            "download does not match uploaded artifact")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        entries = archive.infolist()
        require(len(entries) == len(names) and {entry.orig_filename for entry in entries} == names,
                "unexpected or duplicate archive entries")
        require(sum(entry.file_size for entry in entries) <= limit, "expanded archive exceeds size limit")
        for entry in entries:
            mode = stat.S_IFMT(entry.external_attr >> 16)
            require(mode in (0, stat.S_IFREG) and not entry.external_attr & 0x18
                    and not entry.flag_bits & 1
                    and entry.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED),
                    "unsupported archive entry")
        result = {}
        for entry in entries:
            with archive.open(entry) as stream:
                contents = stream.read(entry.file_size + 1)
            require(len(contents) == entry.file_size, "invalid archive entry size")
            result[entry.filename] = contents
        return result


def _archive_specs(lane, attempt):
    yield f"simulator-{lane}-{attempt}", "evidence.zip", MIB, 30
    if lane == "26":
        yield f"ios-26-action-buttons-{attempt}", "images.zip", 8 * MIB, 7


def verify(lane, commit, directory, base=None, head=None, now=None, *, current=None,
           reviewed_commit=None):
    require(lane in WORKFLOW_IDS and git_id(commit), "invalid lane or commit")
    if now is None:
        now = datetime.now(timezone.utc)
    run = decode(read_limited(directory / "run.json", 8 * MIB))
    if reviewed_commit is not None:
        verify_reviewed_run(run, commit, base, head, current, reviewed_commit)
    verify_run(run, lane, commit, base, head, current=current)
    _verify_job_archives(run, lane, commit, records(directory, "jobs"),
                         records(directory, "artifacts"), directory, now,
                         reviewed_commit=reviewed_commit)
    return run["id"], run["run_attempt"]


def _verify_job_archives(run, lane, commit, jobs, artifacts, directory, now, *,
                         reviewed_commit=None):
    start, end, steps = verify_job(jobs, run, lane, now)
    lines = log_lines(read_limited(directory / "job.log", 64 * MIB))
    verify_checkout(lines, steps[CHECKOUT], commit)
    attempt = run["run_attempt"]
    specs = iter(_archive_specs(lane, attempt))

    name, filename, limit, days = next(specs)
    artifact, digest = verify_artifact(artifacts, name, run, (start, end), now, days)
    verify_upload(lines, steps[UPLOAD_EVIDENCE], name, digest, artifact)
    manifest = decode(read_archive(directory / filename, {"evidence.json"},
                                   limit, artifact, digest)["evidence.json"])
    match(manifest, {
        "workflow": run["path"], "event": run["event"], "run_id": run["id"], "attempt": attempt,
    }, "manifest does not match the run")
    evidence.validate(manifest, lane, commit, reviewed_commit=reviewed_commit)
    if lane == "26":
        name, filename, limit, days = next(specs)
        artifact, digest = verify_artifact(artifacts, name, run, (start, end), now, days)
        verify_upload(lines, steps[UPLOAD_IMAGES], name, digest, artifact)
        images = read_archive(directory / filename, set(evidence.IMAGE_NAMES), limit,
                              artifact, digest)
        for image, data in images.items():
            require(data.startswith(b"\x89PNG\r\n\x1a\n")
                    and hashlib.sha256(data).hexdigest() == manifest["images"][image],
                    "invalid screenshot bytes")
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lane", choices=WORKFLOW_IDS)
    parser.add_argument("commit")
    parser.add_argument("directory", type=Path)
    parser.add_argument("--base")
    parser.add_argument("--head")
    args = parser.parse_args()
    try:
        run, attempt = verify(args.lane, args.commit, args.directory, args.base, args.head)
    except (ValueError, TypeError, KeyError, AttributeError, ArithmeticError, RecursionError, OSError,
            subprocess.SubprocessError, zipfile.BadZipFile, EOFError, RuntimeError, zlib.error):
        print("Simulator evidence is unverified. Check the records, archives and local Git objects.",
              file=sys.stderr)
        return 1
    print(f"Verified iOS {args.lane} run {run} attempt {attempt} at {args.commit}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
