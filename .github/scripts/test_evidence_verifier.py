"""Offline tests for the independent verifier using synthetic GitHub records."""

from contextlib import redirect_stderr, redirect_stdout
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
import math
from pathlib import Path
import stat
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
import warnings
import zipfile

import evidence
from test_evidence import different_trusted_policy
import verify_evidence as verifier


START = datetime(2026, 12, 25, tzinfo=timezone.utc)
NOW = START + timedelta(minutes=15)
BASE = "a" * 40
HEAD = "b" * 40
RUN = 123
ATTEMPT = 2
PNG = b"\x89PNG\r\n\x1a\n"
CHECKOUT_LOG = "[command]/opt/homebrew/bin/git log -1 --format=%H"


def time_at(seconds):
    return (START + timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%SZ")


def zip_bytes(entries, compression=zipfile.ZIP_STORED):
    output = io.BytesIO()
    with zipfile.ZipFile(output, "w", compression=compression) as archive:
        for entry in entries:
            archive.writestr(*entry)
    return output.getvalue()


class Fixture:
    def __init__(self, directory, lane="26", event="pull_request", attempt=ATTEMPT):
        self.directory = directory
        self.lane = lane
        self.attempt = attempt
        self.commit = subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=evidence.ROOT, text=True,
        ).strip()
        self.is_pr = event == "pull_request"
        self.head = HEAD if self.is_pr else self.commit
        branch = {"pull_request": "feature/ci-evidence", "workflow_dispatch": "main",
                  "push": "develop"}[event]
        self.run = {
            **verifier.SUCCESS, "id": RUN, "run_attempt": attempt,
            "workflow_id": verifier.WORKFLOW_IDS[lane], "path": evidence.WORKFLOWS[lane],
            "repository": {"id": 1485204703, "owner": {"id": 4161622}},
            "head_repository": {"id": 1485204703},
            "actor": {"login": "jasontfox"}, "triggering_actor": {"login": "jasontfox"},
            "event": event, "head_sha": self.head,
            "head_branch": branch,
        }
        self.steps = [{
            **verifier.SUCCESS, "name": step, "number": index + 2,
            "started_at": time_at(index * 30), "completed_at": time_at(index * 30 + 29),
        } for index, step in enumerate(verifier.step_names(lane))]
        self.job = {
            **verifier.SUCCESS, "id": 234, "run_id": RUN, "run_attempt": attempt,
            "head_sha": self.head, "name": verifier.JOB_NAMES[lane],
            "labels": [verifier.RUNNER_LABELS[lane]], "runner_group_name": "GitHub Actions",
            "runner_id": 1000000001, "started_at": time_at(0), "completed_at": time_at(300),
            "steps": self.steps,
        }
        self.artifacts = {}
        self.upload_logs = {}
        self.archives = {}
        cases = evidence.inventory()
        self.images = {name: PNG + name.encode("ascii") for name in evidence.IMAGE_NAMES}
        self.manifest = {
            **evidence.identity(self.commit), "lane": lane, "schema": 1,
            "repository": "jasontfox/funraid", "workflow": evidence.WORKFLOWS[lane],
            "event": event, "run_id": RUN, "attempt": attempt, "job": evidence.JOB_KEYS[lane],
            "scheme": "Funraid", "configuration": "Debug",
            "environment": dict(evidence.ENVIRONMENTS[lane]), "suites": {}, "images": {},
        }
        for suite in ("full", "targeted") if lane == "26" else ("full",):
            results = [{"id": case, "outcome": "passed", "seconds": 0.25}
                       for case in cases[suite]]
            self.manifest["suites"][suite] = {
                "selectors": evidence.SELECTORS[suite], "expected": cases[suite],
                "cases": results, "result_sha256": evidence.cases_digest(results),
                "seconds": math.fsum(case["seconds"] for case in results),
            }
        self.evidence_name = f"simulator-{lane}-{attempt}"
        self.set_manifest()
        if lane == "26":
            self.manifest["images"] = {name: hashlib.sha256(data).hexdigest()
                                       for name, data in self.images.items()}
            self.set_manifest()
            self.set_archive("images", zip_bytes(self.images.items()))

    def set_manifest(self):
        self.set_archive("evidence", zip_bytes([("evidence.json", json.dumps(self.manifest))]))

    def set_archive(self, kind, data):
        is_evidence = kind == "evidence"
        step = verifier.UPLOAD_EVIDENCE if is_evidence else verifier.UPLOAD_IMAGES
        name = self.evidence_name if is_evidence else f"ios-26-action-buttons-{self.attempt}"
        artifact_id = 345 if is_evidence else 456
        seconds = verifier.step_names(self.lane).index(step) * 30 + 10
        digest = hashlib.sha256(data).hexdigest()
        size = len(data)
        self.archives[kind] = data
        self.artifacts[kind] = {
            "name": name, "id": artifact_id, "size_in_bytes": size,
            "digest": f"sha256:{digest}", "expired": False, "created_at": time_at(seconds),
            "expires_at": time_at((30 if is_evidence else 7) * 86400 + seconds),
            "workflow_run": {
                "id": RUN, "repository_id": 1485204703, "head_repository_id": 1485204703,
                "head_sha": self.head,
            },
        }
        self.upload_logs[kind] = [
            f"{time_at(seconds)[:-1]}.7770180Z SHA256 digest of uploaded artifact zip is {digest}",
            f"{time_at(seconds)} Finalizing artifact upload",
            f"{time_at(seconds)} Artifact {name} has been successfully uploaded! "
            f"Final size is {size} bytes. Artifact ID is {artifact_id}",
        ]

    def write(self):
        for name, data in self.archives.items():
            (self.directory / f"{name}.zip").write_bytes(data)
        for name, payload in {
            "run": self.run,
            "jobs": {"total_count": 2, "jobs": [self.job, {"name": "Upload internal TestFlight build"}]},
            "artifacts": {"total_count": len(self.artifacts), "artifacts": list(self.artifacts.values())},
        }.items():
            (self.directory / f"{name}.json").write_text(json.dumps(payload), encoding="utf-8")
        lines = [
            f"{time_at(2)[:-1]}.1234567Z {CHECKOUT_LOG}",
            f"{time_at(2)[:-1]}.1234568Z {self.commit}",
            *(line for log in reversed(self.upload_logs.values()) for line in log),
        ]
        (self.directory / "job.log").write_text("\n".join(lines), encoding="utf-8")

    def verify(self, now=NOW, *, reviewed_commit=None):
        parents = (BASE, HEAD) if self.is_pr else (None, None)
        # The checked-in fixtures also run on Actions' depth-one checkout.
        with patch.object(verifier, "merge_parents", return_value=[self.commit, BASE, HEAD]):
            return verifier.verify(self.lane, self.commit, self.directory, *parents, now=now,
                                   reviewed_commit=reviewed_commit)


class VerifierTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        self.fixture = Fixture(self.directory)

    def test_complete_records_for_each_lane_and_event(self):
        for lane, event in [("26", "pull_request"), ("26", "workflow_dispatch"),
                            ("27", "pull_request"), ("27", "workflow_dispatch")]:
            with self.subTest(lane=lane, event=event):
                fixture = Fixture(self.directory, lane, event)
                fixture.write()
                self.assertEqual(fixture.verify(), (RUN, ATTEMPT))

    def test_rejects_historical_develop_push_on_first_attempt_and_rerun(self):
        for lane in ("26", "27"):
            for attempt in (1, 2):
                with self.subTest(lane=lane, attempt=attempt), self.assertRaisesRegex(
                    ValueError, "unexpected workflow event"
                ):
                    fixture = Fixture(self.directory, lane, "push", attempt)
                    fixture.write()
                    fixture.verify()

    def test_reviewed_proof_accepts_only_the_exact_completed_pr_commit(self):
        fixture = self.fixture
        fixture.write()
        with patch.object(evidence, "_git", side_effect=different_trusted_policy):
            with self.assertRaisesRegex(ValueError, "differ from the trusted checkout"):
                fixture.verify()
            self.assertEqual(fixture.verify(reviewed_commit=fixture.commit), (RUN, ATTEMPT))
            with self.assertRaisesRegex(ValueError, "exact completed PR"):
                fixture.verify(reviewed_commit=HEAD)
            fixture.run.update(status="in_progress", conclusion=None)
            fixture.write()
            with self.assertRaisesRegex(ValueError, "unexpected reviewed workflow"):
                fixture.verify(reviewed_commit=fixture.commit)

    def test_reviewed_proof_cannot_opt_in_dispatch(self):
        fixture = Fixture(self.directory, event="workflow_dispatch")
        fixture.write()
        with self.assertRaisesRegex(ValueError, "exact completed PR"):
            fixture.verify(reviewed_commit=fixture.commit)

    def test_rejects_wrong_ordered_git_parents(self):
        with patch.object(verifier, "merge_parents", return_value=[self.fixture.commit, HEAD, BASE]):
            with self.assertRaisesRegex(ValueError, "merge parents"):
                verifier.verify_run(self.fixture.run, "26", self.fixture.commit, BASE, HEAD)

    def test_rejects_wrong_workflow_and_run_identities(self):
        for path, value in [
            (("repository", "id"), 1), (("repository", "owner", "id"), 1),
            (("head_repository", "id"), 1), (("actor", "login"), "someone"),
            (("triggering_actor", "login"), "someone"), (("workflow_id",), 1),
            (("path",), "elsewhere.yml"), (("head_sha",), BASE), (("event",), "push"),
            (("conclusion",), "failure"), (("status",), "in_progress"), (("run_attempt",), 3),
        ]:
            with self.subTest(path=path):
                fixture = Fixture(self.directory)
                record = fixture.run
                for key in path[:-1]:
                    record = record[key]
                record[path[-1]] = value
                fixture.write()
                with self.assertRaises(ValueError):
                    fixture.verify()

    def test_rejects_unhosted_and_carried_jobs(self):
        for key, value in [("labels", ["self-hosted"]), ("runner_group_name", "Local"),
                           ("runner_id", True), ("run_attempt", 1), ("head_sha", BASE),
                           ("run_id", 1), ("name", "other job")]:
            with self.subTest(field=key):
                fixture = Fixture(self.directory)
                fixture.job[key] = value
                fixture.write()
                with self.assertRaises(ValueError):
                    fixture.verify()

    def test_rejects_skipped_duplicate_reordered_and_missing_steps(self):
        fixture = self.fixture
        for conclusion in ("skipped", "failure"):
            fixture.steps[2]["conclusion"] = conclusion
            fixture.write()
            with self.assertRaisesRegex(ValueError, "job step"):
                fixture.verify()
        fixture.steps[2]["conclusion"] = "success"
        duplicate = {**fixture.steps[-1], "number": fixture.steps[-1]["number"] + 1}
        fixture.steps.append(duplicate)
        fixture.write()
        with self.assertRaisesRegex(ValueError, "duplicate"):
            fixture.verify()
        fixture.steps.pop()
        fixture.steps[2]["name"], fixture.steps[3]["name"] = (
            fixture.steps[3]["name"], fixture.steps[2]["name"],
        )
        fixture.write()
        with self.assertRaisesRegex(ValueError, "out-of-order"):
            fixture.verify()
        fixture.steps.pop()
        fixture.write()
        with self.assertRaisesRegex(ValueError, "missing"):
            fixture.verify()

    def test_rejects_incomplete_metadata_pages(self):
        for name, count in [("jobs", 3), ("artifacts", 3)]:
            with self.subTest(page=name):
                self.fixture.write()
                path = self.directory / f"{name}.json"
                records = json.loads(path.read_text())
                records["total_count"] = count
                path.write_text(json.dumps(records))
                with self.assertRaisesRegex(ValueError, "incomplete"):
                    self.fixture.verify()

    def test_rejects_wrong_checkout_and_artifact_uploads(self):
        fixture = self.fixture
        for old, new in [
            (fixture.commit, BASE), ("Artifact ID is 345", "Artifact ID is 999"),
            ("SHA256 digest of uploaded artifact zip is ", "Unrelated digest "),
            (time_at(250)[:-1], time_at(10)[:-1]),
        ]:
            with self.subTest(line=old):
                fixture.write()
                path = self.directory / "job.log"
                log = path.read_text()
                path.write_text(log.replace(old, new))
                with self.assertRaises(ValueError):
                    fixture.verify()

    def test_rejects_wrong_and_stale_artifacts(self):
        for field, value in [("expired", True), ("expires_at", time_at(301)),
                             ("created_at", time_at(310)), ("id", 987),
                             ("digest", "sha256:" + "0" * 64),
                             ("workflow_run", {"id": RUN + 1})]:
            with self.subTest(field=field):
                fixture = Fixture(self.directory)
                fixture.artifacts["evidence"][field] = value
                fixture.write()
                with self.assertRaises(ValueError):
                    fixture.verify()
        for lane, days in [("26", 8), ("27", 31)]:
            with self.subTest(lane=lane):
                fixture = Fixture(self.directory, lane)
                for artifact in fixture.artifacts.values():
                    artifact["expires_at"] = time_at(40 * 86400)
                fixture.write()
                with self.assertRaisesRegex(ValueError, "validity window"):
                    fixture.verify(NOW + timedelta(days=days))

    def test_rejects_missing_screenshots_wrong_signature_and_digest(self):
        fixture = self.fixture
        fixture.write()
        (self.directory / "images.zip").unlink()
        with self.assertRaises(FileNotFoundError):
            fixture.verify()
        name, data = next(iter(fixture.images.items()))
        for images in [{name: data}, {**fixture.images, name: b"invalid"},
                       {**fixture.images, name: PNG + b"wrong image"}]:
            fixture.set_archive("images", zip_bytes(images.items()))
            fixture.write()
            with self.assertRaises(ValueError):
                fixture.verify()

    def test_rejects_bad_manifest_test_results_and_environment(self):
        for change in ("skipped", "duplicate", "toolchain", "manifest attempt", "tree"):
            with self.subTest(change=change):
                fixture = Fixture(self.directory)
                targeted = fixture.manifest["suites"]["targeted"]
                if change == "skipped":
                    targeted["cases"][0]["outcome"] = "skipped"
                elif change == "duplicate":
                    targeted["cases"][0] = targeted["cases"][1]
                elif change == "toolchain":
                    fixture.manifest["environment"]["xcode_build"] = "local"
                elif change == "manifest attempt":
                    fixture.manifest["attempt"] += 1
                else:
                    fixture.manifest["tree"] = BASE
                fixture.set_manifest()
                fixture.write()
                with self.assertRaises(ValueError):
                    fixture.verify()

    def test_rejects_archive_damage_even_if_download_matches_metadata(self):
        fixture = self.fixture
        fixture.write()
        (self.directory / "evidence.zip").write_bytes(b"substituted ZIP")
        with self.assertRaisesRegex(ValueError, "download does not match"):
            fixture.verify()
        crc_zip = zip_bytes([("evidence.json", b"manifest payload")])
        for archive in [b"not a ZIP", crc_zip.replace(b"manifest payload", b"manifest PAYLOAD")]:
            fixture.set_archive("evidence", archive)
            fixture.write()
            with self.assertRaises(zipfile.BadZipFile):
                fixture.verify()

    def test_rejects_ambiguous_special_and_oversized_entries(self):
        symlink = zipfile.ZipInfo("evidence.json")
        symlink.create_system = 3
        symlink.external_attr = (stat.S_IFLNK | 0o777) << 16
        attacks = [
            zip_bytes([("../evidence.json", "{}")]),
            zip_bytes([(symlink, "other-file")]),
            zip_bytes([("evidence.json", b" " * (verifier.MIB + 1))]),
            zip_bytes([("evidence.json", b" " * (verifier.MIB + 1))], zipfile.ZIP_DEFLATED),
        ]
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            attacks.append(zip_bytes([("evidence.json", "{}"), ("evidence.json", "{}")]))
        encrypted = bytearray(zip_bytes([("evidence.json", "{}")]))
        central_header = encrypted.index(b"PK\x01\x02")
        encrypted[central_header + 8] |= 1
        attacks.append(bytes(encrypted))
        for archive in attacks:
            with self.subTest(size=len(archive)):
                self.fixture.set_archive("evidence", archive)
                self.fixture.write()
                with self.assertRaises(ValueError):
                    self.fixture.verify()

    def test_rejects_ambiguous_and_nonfinite_json(self):
        for body in [b'{"attempt":1,"attempt":2}', b'{"seconds":NaN}', b'{"seconds":1e999}']:
            with self.subTest(body=body):
                self.fixture.set_archive("evidence", zip_bytes([("evidence.json", body)]))
                self.fixture.write()
                with self.assertRaisesRegex(ValueError, "JSON"):
                    self.fixture.verify()

    def test_cli_failure_does_not_disclose_malformed_input(self):
        fixture = Fixture(self.directory, "27", "workflow_dispatch")
        fixture.write()
        (self.directory / "run.json").write_text("private malformed metadata")
        with patch("sys.argv", ["verify_evidence.py", "27", fixture.commit, str(self.directory)]):
            with redirect_stderr(io.StringIO()) as error, redirect_stdout(io.StringIO()) as output:
                self.assertEqual(verifier.main(), 1)
        self.assertIn("unverified", error.getvalue())
        self.assertNotIn("private malformed metadata", error.getvalue())
        self.assertEqual(output.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
