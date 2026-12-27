"""Acquire read-only GitHub records for the protected simulator verifier."""

from contextlib import contextmanager
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from urllib.parse import quote
import zipfile
import zlib

import evidence
import verify_evidence as verifier


REPOSITORY = "jasontfox/funraid"
ORIGIN = f"https://github.com/{REPOSITORY}.git"
AUTH = ("GH_TOKEN", "GITHUB_TOKEN", "GH_ENTERPRISE_TOKEN", "GITHUB_ENTERPRISE_TOKEN")
MIB = verifier.MIB
require = verifier.require
match = verifier.match


def _read(command, limit, **kwargs):
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                          stdin=subprocess.DEVNULL, **kwargs) as process:
        try:
            data = process.stdout.read(limit + 1)
            require(len(data) <= limit, "response exceeds size limit")
            require(process.wait() == 0, "acquisition command failed")
            return data
        finally:
            if process.returncode is None:
                process.kill()


def _download(path, limit):
    return _read(["gh", "api", "--hostname", "github.com", "--allow-escape-sequences",
                  f"repos/{REPOSITORY}/{path}"], limit)


def api(path):
    """Read one bounded repository-relative JSON response."""
    return verifier.decode(_download(path, 8 * MIB))


def _git(*args):
    env = {
        "PATH": os.environ.get("PATH", os.defpath),
        "GIT_CONFIG_NOSYSTEM": "1",
        "GIT_CONFIG_GLOBAL": os.devnull,
        "GIT_TERMINAL_PROMPT": "0",
    }
    return _read(["git", "--no-replace-objects", "-c", "credential.helper=", *args],
                 8 * MIB, env=env, cwd=evidence.ROOT)


@contextmanager
def _without_tokens():
    tokens = {key: os.environ.pop(key) for key in AUTH if key in os.environ}
    try:
        yield
    finally:
        os.environ.update(tokens)


def fetch(ref):
    """Retrieve an immutable commit or numeric GitHub test merge without checkout."""
    require(isinstance(ref, str)
            and (verifier.git_id(ref) or re.fullmatch(r"refs/pull/[1-9][0-9]*/merge", ref)),
            "invalid fetch ref")
    _git("fetch", "--no-tags", "--no-recurse-submodules", "--no-auto-gc", ORIGIN, ref)
    commit = _git("rev-parse", "--verify", "FETCH_HEAD^{commit}").decode("ascii").strip()
    require(verifier.git_id(commit) and (not verifier.git_id(ref) or commit == ref),
            "unexpected fetched commit")
    return commit


def _save_json(path, record):
    data = json.dumps(record, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
    require(len(data) <= 8 * MIB, "metadata exceeds size limit")
    path.write_bytes(data)


def _records(directory, path, key):
    _save_json(directory / f"{key}.json", api(path))
    return verifier.records(directory, key)


def _unique_named(records, name):
    selected = [record for record in records if record.get("name") == name]
    require(len(selected) == 1 and verifier.positive(selected[0].get("id")),
            "missing or ambiguous named record")
    return selected[0]


def _repo(repository):
    match(repository, {"id": verifier.REPOSITORY_ID}, "unexpected repository")
    match(repository["owner"], {"id": verifier.OWNER_ID}, "unexpected repository owner")


def _historical_pr(run, commit, tree):
    with _without_tokens():
        parents = verifier.merge_parents(commit)
    require(len(parents) == 3 and parents[0] == commit and parents[2] == run["head_sha"]
            and all(verifier.git_id(parent) for parent in parents), "unexpected merge parents")
    _, base, head = parents
    record = api(f"git/commits/{commit}")
    match(record, {"sha": commit}, "unexpected GitHub commit")
    match(record["tree"], {"sha": tree}, "unexpected GitHub tree")
    require([parent["sha"] for parent in record["parents"]] == [base, head],
            "unexpected GitHub parents")

    branch = run["head_branch"]
    query = quote(f"jasontfox:{branch}", safe="")
    prs = api(f"pulls?state=all&base=main&head={query}&per_page=100")
    require(type(prs) is list and len(prs) < 100, "incomplete historical PR records")
    matches = [pr for pr in prs if pr["base"]["sha"] == base and pr["head"]["sha"] == head
               and pr["base"]["ref"] == "main" and pr["head"]["ref"] == branch]
    require(len(matches) == 1, "missing or ambiguous historical PR")
    pr = matches[0]
    require(verifier.positive(pr["number"]), "invalid historical PR number")
    match(pr["user"], {"login": "jasontfox", "id": verifier.OWNER_ID}, "unexpected PR author")
    for side in ("base", "head"):
        _repo(pr[side]["repo"])
    associated = run["pull_requests"]
    require(type(associated) is list
            and (not associated or [item["number"] for item in associated] == [pr["number"]]),
            "unexpected run PR association")
    return base, head


def _checkout(log, interval):
    messages = verifier.step_log(verifier.log_lines(log), interval)
    outputs = [messages[index + 1] for index, message in enumerate(messages[:-1])
               if verifier.CHECKOUT_COMMAND.fullmatch(message)]
    require(len(outputs) == 1 and verifier.git_id(outputs[0]), "invalid logged checkout")
    return fetch(outputs[0])


def _proof(run, lane, commit, base, head, directory, *, current=None, reviewed_commit=None):
    now = datetime.now(timezone.utc)
    verifier.verify_run_metadata(run, lane, commit, current=current)
    run_id, attempt = run["id"], run["run_attempt"]
    endpoint = f"actions/runs/{run_id}"
    _repo(run["repository"])
    _repo(run["head_repository"])
    for field in ("actor", "triggering_actor"):
        match(run[field], {"login": "jasontfox"}, "unexpected workflow actor")
    require(verifier.git_id(run["head_sha"]), "invalid run head")
    if reviewed_commit is not None:
        verifier.verify_reviewed_run(run, commit, base, head, current, reviewed_commit)
    if reviewed_commit is not None or run["event"] == "workflow_dispatch":
        verifier.verify_run(run, lane, commit, base, head, current=current)

    _save_json(directory / "run.json", run)
    jobs = _records(directory, f"{endpoint}/attempts/{attempt}/jobs?per_page=100", "jobs")
    job_id = _unique_named(jobs, verifier.JOB_NAMES[lane])["id"]
    start, end, steps = verifier.verify_job(jobs, run, lane, now)
    log = _download(f"actions/jobs/{job_id}/logs", 64 * MIB)
    (directory / "job.log").write_bytes(log)

    historical = commit is None
    if historical:
        require(base is None and head is None, "incomplete proof identity")
        commit = _checkout(log, steps[verifier.CHECKOUT])
    with _without_tokens():
        tree = evidence.identity(commit, reviewed_commit=reviewed_commit)["tree"]
    require(verifier.git_id(tree), "invalid tested tree")
    if historical:
        base, head = _historical_pr(run, commit, tree)

    artifacts = _records(directory, f"{endpoint}/artifacts?per_page=100", "artifacts")
    evidence_name = f"simulator-{lane}-{attempt}"
    for name, filename, limit, retention in verifier._archive_specs(lane, attempt):
        artifact, _ = verifier.verify_artifact(artifacts, name, run, (start, end), now, retention)
        require(artifact["size_in_bytes"] <= limit, "artifact exceeds size limit")
        (directory / filename).write_bytes(_download(f"actions/artifacts/{artifact['id']}/zip", limit))

    with _without_tokens():
        verified = verifier.verify(lane, commit, directory, base, head, current=current,
                                   reviewed_commit=reviewed_commit)
    require(verified == (run_id, attempt), "unexpected verified run")
    artifact, digest = verifier.verify_artifact(artifacts, evidence_name, run, (start, end), now, 30)
    manifest = verifier.decode(verifier.read_archive(
        directory / "evidence.zip", {"evidence.json"}, MIB, artifact, digest)["evidence.json"])
    require(api(endpoint) == run, "run changed while verifying proof")
    return _proof_fields(commit, tree, job_id, manifest)


def _proof_fields(commit, tree, job_id, manifest):
    return {
        "commit": commit, "tree": tree, "job_id": job_id, "images": manifest["images"],
        "cases": {
            name: [[case["id"], case["outcome"]] for case in suite["cases"]]
            for name, suite in manifest["suites"].items()
        },
    }


def proof(run, lane, commit=None, base=None, head=None, *, current=None, reviewed_commit=None):
    """Return the verified tested tree, job and comparable simulator results."""
    try:
        with TemporaryDirectory(prefix="ci-shadow-") as private:
            return _proof(run, lane, commit, base, head, Path(private), current=current,
                          reviewed_commit=reviewed_commit)
    except (ValueError, TypeError, KeyError, AttributeError, ArithmeticError, OSError,
            subprocess.SubprocessError, zipfile.BadZipFile, EOFError, RuntimeError, zlib.error):
        raise ValueError("Simulator proof unavailable") from None


def recovery_proof(run, lane, commit, jobs, artifacts, log, archives, now, *,
                   base, head, current_merge):
    """Verify one original PR job using injected records from a validated run."""
    try:
        require(lane in verifier.WORKFLOW_IDS and base != head
                and all(map(verifier.git_id, (commit, current_merge, base, head))),
                "invalid recovery checkout identity")
        match(run, {
            "event": "pull_request", "head_sha": head, "run_attempt": 1,
            "workflow_id": verifier.WORKFLOW_IDS[lane], "path": evidence.WORKFLOWS[lane],
        }, "unexpected recovery run")
        require(verifier.positive(run["id"]), "invalid recovery run identity")
        require(type(jobs) is list and type(artifacts) is list
                and type(log) is bytes and len(log) <= 64 * MIB
                and type(archives) is dict and all(map(verifier.positive, archives)),
                "invalid recovery evidence inputs")
        with _without_tokens():
            for checked in (commit, current_merge):
                require(verifier.merge_parents(checked) == [checked, base, head],
                        "unexpected recovery merge parents")
            tree = evidence.identity(commit)["tree"]
            require(verifier.git_id(tree) and evidence.identity(current_merge)["tree"] == tree
                    and evidence.same_policy(base, commit), "unexpected recovery merge tree or policy")

        job_id = _unique_named(jobs, verifier.JOB_NAMES[lane])["id"]
        require(sum(job.get("id") == job_id for job in jobs) == 1, "duplicate recovery job ID")
        start, end, _ = verifier.verify_job(jobs, run, lane, now)
        proof_artifacts = {}
        expiry = []
        with TemporaryDirectory(prefix="ci-recovery-") as private:
            directory = Path(private)
            (directory / "job.log").write_bytes(log)
            for name, filename, limit, retention in verifier._archive_specs(lane, run["run_attempt"]):
                artifact, _ = verifier.verify_artifact(artifacts, name, run, (start, end), now, retention)
                artifact_id = artifact["id"]
                require(sum(record.get("id") == artifact_id for record in artifacts) == 1,
                        "duplicate recovery artifact ID")
                expires = min(verifier.timestamp(artifact["expires_at"]),
                              verifier.timestamp(artifact["created_at"]) + timedelta(days=retention))
                require(now < expires, "expired recovery artifact")
                data = archives[artifact_id]
                require(type(data) is bytes and len(data) == artifact["size_in_bytes"] <= limit,
                        "invalid recovery archive bytes")
                (directory / filename).write_bytes(data)
                proof_artifacts[name] = {"id": artifact_id, "digest": artifact["digest"]}
                expiry.append(expires)
            with _without_tokens():
                manifest = verifier._verify_job_archives(run, lane, commit, jobs, artifacts, directory, now)
        return {
            **_proof_fields(commit, tree, job_id, manifest),
            "artifacts": proof_artifacts,
            "expires_at": min(expiry).isoformat().replace("+00:00", "Z"),
        }
    except (ValueError, TypeError, KeyError, AttributeError, ArithmeticError, OSError,
            subprocess.SubprocessError, zipfile.BadZipFile, EOFError, RuntimeError, zlib.error):
        raise ValueError("Simulator recovery proof unavailable") from None
