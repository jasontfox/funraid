"""Offline tests for the shared simulator evidence contract."""

import copy
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import evidence


def git(*args):
    return subprocess.check_output(["git", *args], cwd=evidence.ROOT)


READ_GIT = evidence._git


def different_trusted_policy(*args):
    if args == ("rev-parse", "HEAD"):
        return b"0" * 40 + b"\n"
    if args[:4] == ("ls-tree", "-r", "-z", "0" * 40):
        return b"synthetic differing policy"
    return READ_GIT(*args)


def manifest_for(lane, identity):
    ids = evidence.inventory()
    names = ("full", "targeted") if lane == "26" else ("full",)
    suites = {}
    for name in names:
        cases = [{"id": case, "outcome": "passed", "seconds": 0.125} for case in ids[name]]
        suites[name] = {
            "selectors": evidence.SELECTORS[name][:],
            "expected": ids[name],
            "cases": cases,
            "result_sha256": evidence.cases_digest(cases),
            "seconds": math.fsum(case["seconds"] for case in cases),
        }
    return {
        **identity,
        "schema": 1,
        "lane": lane,
        "repository": "jasontfox/funraid",
        "workflow": evidence.WORKFLOWS[lane],
        "event": "pull_request",
        "run_id": 2,
        "attempt": 1,
        "job": evidence.JOB_KEYS[lane],
        "scheme": "Funraid",
        "configuration": "Debug",
        "environment": evidence.ENVIRONMENTS[lane].copy(),
        "suites": suites,
        "images": dict.fromkeys(evidence.IMAGE_NAMES, "a" * 64) if lane == "26" else {},
    }


class EvidenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.commit = git("rev-parse", "HEAD").decode("ascii").strip()
        cls.identity = evidence.identity(cls.commit)

    def test_identity_hashes_exact_git_output(self):
        paths = [
            ".github", "FunraidTests", "Funraid.xcodeproj", "scripts",
            "docs/designs/ci-baseline-cases.json",
        ]
        self.assertEqual(self.identity, {
            "commit": self.commit,
            "tree": git("rev-parse", f"{self.commit}^{{tree}}").decode("ascii").strip(),
            "policy_sha256": hashlib.sha256(git("ls-tree", "-r", "-z", self.commit, "--", *paths)).hexdigest(),
            "fixtures_sha256": hashlib.sha256(git("ls-tree", "-r", "-z", self.commit, "--", "FunraidTests")).hexdigest(),
        })

    def test_identity_rejects_refs_noncommits_and_missing_objects(self):
        for commit in ("HEAD", "--help", "a" * 39, "0" * 40, self.identity["tree"]):
            with self.subTest(commit=commit), self.assertRaises(ValueError):
                evidence.identity(commit)

    def test_identity_compares_reported_paths_to_trusted_commit(self):
        with patch.object(evidence, "_git", side_effect=different_trusted_policy):
            with self.assertRaisesRegex(ValueError, "differ from the trusted checkout"):
                evidence.identity(self.commit)
            self.assertEqual(evidence.identity(self.commit, reviewed_commit=self.commit), self.identity)
            with self.assertRaisesRegex(ValueError, "Reviewed commit differs"):
                evidence.identity(self.commit, reviewed_commit="0" * 40)

    def test_valid_lanes(self):
        for lane, event in (("26", "pull_request"), ("26", "workflow_dispatch"),
                            ("27", "pull_request"), ("27", "workflow_dispatch")):
            with self.subTest(lane=lane, event=event):
                manifest = manifest_for(lane, self.identity)
                manifest["event"] = event
                evidence.validate(manifest, lane, self.commit)

    def test_rejects_push_manifests_on_first_attempt_and_rerun(self):
        for lane in ("26", "27"):
            for attempt in (1, 2):
                with self.subTest(lane=lane, attempt=attempt):
                    manifest = manifest_for(lane, self.identity)
                    manifest.update(event="push", attempt=attempt)
                    with self.assertRaisesRegex(ValueError, "Invalid manifest metadata"):
                        evidence.validate(manifest, lane, self.commit)

    def test_docs_diff_uses_paths_and_both_file_modes(self):
        with tempfile.TemporaryDirectory() as directory, patch.object(evidence, "ROOT", Path(directory)):
            root = evidence.ROOT
            git("init", "-q")

            def make_commit():
                git("add", "-A")
                git("-c", "user.name=Fixture", "-c", "user.email=fixture@example.com",
                    "commit", "-qm", "fixture")
                return git("rev-parse", "HEAD").decode().strip()

            (root / "README.md").write_text("base")
            base = make_commit()
            self.assertFalse(evidence.docs_only(base, base))
            (root / "README.md").unlink()
            path = root / "docs/designs/new-doc.md"
            path.parent.mkdir(parents=True)
            path.write_text("addition")
            docs = make_commit()
            self.assertTrue(evidence.docs_only(base, docs))
            (root / "CONTRIBUTING.md").write_text("contributing")
            more_docs = make_commit()
            self.assertTrue(evidence.docs_only(base, more_docs))

            for name in ("AGENTS.md", "docs/designs/AGENTS.md", "docs/designs/nested/guide.md",
                         "docs/designs/unicode–dash.md", "docs/designs/space guide.md",
                         "docs/designs/tricky.md\nfile.md", "docs/designs/release.json"):
                with self.subTest(path=name):
                    invalid = root / name
                    invalid.parent.mkdir(parents=True, exist_ok=True)
                    invalid.write_text("not permitted")
                    self.assertFalse(evidence.docs_only(base, make_commit()))
                    invalid.unlink()
                    make_commit()

            path.chmod(0o755)
            executable = make_commit()
            self.assertFalse(evidence.docs_only(base, executable))
            self.assertFalse(evidence.docs_only(executable, docs))
            path.unlink()
            path.symlink_to("../target")
            self.assertFalse(evidence.docs_only(base, make_commit()))

    def test_docs_diff_rejects_unfamiliar_raw_records(self):
        for record in (b"malformed", b":100644 100644 x y R100\0README.md\0CONTRIBUTING.md\0"):
            with self.subTest(record=record), patch.object(evidence, "_git", return_value=record):
                self.assertFalse(evidence.docs_only(self.commit, self.commit))

    def test_disabled_scheme(self):
        self.assert_invalid_inventory(
            (evidence.ROOT / evidence.SCHEME).read_text().replace('skipped="NO"', 'skipped="YES"'),
            evidence.inventory(),
        )

    def test_inventory_without_one_targeted_class(self):
        ids = evidence.inventory()
        for name in ids:
            ids[name] = [case for case in ids[name] if ".DockerClientTests/" not in case]
        self.assert_invalid_inventory((evidence.ROOT / evidence.SCHEME).read_text(), ids)

    def assert_invalid_inventory(self, scheme, ids):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for path, contents in ((evidence.SCHEME, scheme), (evidence.INVENTORY, json.dumps(ids))):
                target = root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(contents, encoding="utf-8")
            with patch.object(evidence, "ROOT", root), self.assertRaises(ValueError):
                evidence.inventory()

    def test_invalid_results_with_recomputed_digest(self):
        for challenge in ("duplicate", "missing class", "out of order", "skipped"):
            with self.subTest(challenge=challenge):
                manifest = manifest_for("26", self.identity)
                suite = manifest["suites"]["targeted"]
                cases = suite["cases"]
                if challenge == "duplicate":
                    cases[1] = cases[0].copy()
                elif challenge == "missing class":
                    cases[:] = [case for case in cases if ".DockerClientTests/" not in case["id"]]
                elif challenge == "out of order":
                    cases[0], cases[1] = cases[1], cases[0]
                else:
                    cases[0]["outcome"] = "skipped"
                suite["seconds"] = math.fsum(case["seconds"] for case in cases)
                suite["result_sha256"] = evidence.cases_digest(cases)
                with self.assertRaises(ValueError):
                    evidence.validate(manifest, "26", self.commit)

    def test_invalid_fields(self):
        challenges = (
            (("suites", "full", "selectors"), ["FunraidTests/DockerClientTests"]),
            (("suites", "full", "result_sha256"), "0" * 64),
            (("suites", "full", "seconds"), 1),
            (("suites", "full", "expected"), tuple(evidence.inventory()["full"])),
            (("fixtures_sha256",), "0" * 64),
            (("environment", "xcode"), "999"),
            (("environment", "runner_image"), "local"),
            (("images",), {}),
            (("images", "ActionButtons-Standard.png"), "A" * 64),
            (("schema",), True),
            (("run_id",), 1.0),
            (("attempt",), 0),
            (("event",), "workflow_run"),
            (("suites", "full", "cases", 0, "extra"), True),
            (("extra",), True),
        )
        base = manifest_for("26", self.identity)
        for path, value in challenges:
            with self.subTest(path=path):
                manifest = copy.deepcopy(base)
                parent = manifest
                for key in path[:-1]:
                    parent = parent[key]
                parent[path[-1]] = value
                with self.assertRaises(ValueError):
                    evidence.validate(manifest, "26", self.commit)

    def test_invalid_durations_at_both_levels(self):
        for value in (float("nan"), float("inf"), -float("inf"), -1, True, "0", 10 ** 400):
            for level in ("suite", "case"):
                with self.subTest(value=value, level=level):
                    manifest = manifest_for("27", self.identity)
                    suite = manifest["suites"]["full"]
                    entry = suite if level == "suite" else suite["cases"][0]
                    entry["seconds"] = value
                    with self.assertRaisesRegex(ValueError, "Invalid test duration"):
                        evidence.validate(manifest, "27", self.commit)

    def test_total_preserves_small_case_durations(self):
        manifest = manifest_for("27", self.identity)
        suite = manifest["suites"]["full"]
        cases = suite["cases"]
        for case in cases:
            case["seconds"] = 0.0
        cases[0]["seconds"] = float(2 ** 53)
        cases[1]["seconds"] = cases[2]["seconds"] = 1.0
        suite["result_sha256"] = evidence.cases_digest(cases)
        suite["seconds"] = float(2 ** 53 + 2)
        evidence.validate(manifest, "27", self.commit)
        suite["seconds"] = float(2 ** 53)
        with self.assertRaisesRegex(ValueError, "differs from the case total"):
            evidence.validate(manifest, "27", self.commit)


if __name__ == "__main__":
    unittest.main()
