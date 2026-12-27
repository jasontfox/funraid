"""Offline acquisition fixtures that hand synthetic GitHub records to the real verifier."""

from copy import deepcopy
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

import shadow_proof as proof
from test_evidence import different_trusted_policy
from test_evidence_verifier import ATTEMPT, BASE, HEAD, NOW, RUN, Fixture, zip_bytes
import verify_evidence as verifier


class AcquisitionTests(unittest.TestCase):
    def test_read_enforces_limit_and_preserves_bytes(self):
        command = [sys.executable, "-c", "import sys; sys.stdout.buffer.write(b'abc\\x00')"]
        self.assertEqual(proof._read(command, 4), b"abc\x00")
        with self.assertRaises(ValueError):
            proof._read(command, 3)

    def test_metadata_decode_rejects_duplicate_keys_and_invalid_utf8(self):
        for data in (b'{"entry":{"id":1,"id":2}}', b'{"id":NaN}', b"\xff"):
            with self.subTest(data=data), patch.object(proof, "_read", return_value=data):
                with self.assertRaises(ValueError):
                    proof.api(f"actions/runs/{RUN}")

    def test_api_uses_fixed_repository_and_metadata_limit(self):
        path = f"actions/runs/{RUN}"
        with patch.object(proof, "_read", return_value=b'{"id":123}') as read:
            self.assertEqual(proof.api(path), {"id": RUN})
        command, limit = read.call_args.args[:2]
        self.assertEqual(command, ["gh", "api", "--hostname", "github.com",
                                   "--allow-escape-sequences", f"repos/jasontfox/funraid/{path}"])
        self.assertEqual(limit, 8 * verifier.MIB)

    def test_fetch_rejects_nonliteral_refs_before_running_git(self):
        with patch.object(proof, "_read") as read:
            for ref in ("main", "--help", HEAD.upper(), "refs/pull/2/head", "refs/pull/x/merge"):
                with self.subTest(ref=ref), self.assertRaises(ValueError):
                    proof.fetch(ref)
            read.assert_not_called()


    def test_fetch_uses_public_origin_and_does_not_pass_tokens_to_git(self):
        ref = "refs/pull/99/merge"
        with patch.dict(os.environ, {"GH_TOKEN": "synthetic-token"}), \
                patch.object(proof, "_read", side_effect=[b"", HEAD.encode()]) as read:
            self.assertEqual(proof.fetch(ref), HEAD)
        command = read.call_args_list[0].args[0]
        self.assertEqual(command[:2], ["git", "--no-replace-objects"])
        self.assertIn("--no-tags", command)
        self.assertIn("--no-recurse-submodules", command)
        self.assertEqual(command[-2:], ["https://github.com/jasontfox/funraid.git", ref])
        for call in read.call_args_list:
            self.assertNotIn("GH_TOKEN", call.kwargs["env"])


class ProofFixture:
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.directory = Path(temp.name)
        self.verify = verifier.verify

    def prepare(self, lane="26", event="pull_request", attempt=ATTEMPT):
        fixture = self.fixture = Fixture(self.directory, lane, event, attempt)
        self.job_id = fixture.job["id"]
        fixture.run["pull_requests"] = [{"number": 99}] if fixture.is_pr else []
        repository = fixture.run["repository"]
        fixture.run["head_repository"] = repository
        self.pr = {
            "number": 99, "state": "closed", "user": {"login": "jasontfox", "id": 4161622},
            "base": {"ref": "main", "sha": BASE, "repo": repository},
            "head": {"ref": fixture.run["head_branch"], "sha": HEAD, "repo": repository},
        }
        self.commit_record = {
            "sha": fixture.commit, "tree": {"sha": fixture.manifest["tree"]},
            "parents": [{"sha": BASE}, {"sha": HEAD}],
        }
        self.run_after = deepcopy(fixture.run)
        self.prs = [self.pr]
        self.extra_jobs = []
        self.downloads = []
        self.verified_dirs = []
        return fixture

    def api(self, path):
        fixture = self.fixture
        url = urlsplit(path)
        endpoint = url.path
        if endpoint == f"actions/runs/{RUN}":
            return self.run_after
        if endpoint == f"actions/runs/{RUN}/attempts/{fixture.attempt}/jobs":
            jobs = [fixture.job, *self.extra_jobs]
            return {"total_count": len(jobs), "jobs": jobs}
        if endpoint == f"actions/runs/{RUN}/artifacts":
            artifacts = list(fixture.artifacts.values())
            return {"total_count": len(artifacts), "artifacts": artifacts}
        if endpoint == f"git/commits/{fixture.commit}":
            return self.commit_record
        if endpoint == "pulls":
            params = parse_qs(url.query)
            self.assertEqual(params["state"], ["all"])
            self.assertEqual(params["base"], ["main"])
            self.assertEqual(params["head"], [f"jasontfox:{fixture.run['head_branch']}"])
            return self.prs
        self.fail(f"Unexpected API call {path}")

    def download(self, path, limit):
        self.downloads.append((path, limit))
        if path == f"actions/jobs/{self.job_id}/logs":
            return (self.directory / "job.log").read_bytes()
        for kind, artifact in self.fixture.artifacts.items():
            if path == f"actions/artifacts/{artifact['id']}/zip":
                return self.fixture.archives[kind]
        self.fail(f"Unexpected download {path}")

    def verify_fixture(self, lane, commit, directory, base=None, head=None, *, current=None, reviewed_commit=None):
        directory = Path(directory)
        self.verified_dirs.append(directory)
        self.assertEqual((lane, commit), (self.fixture.lane, self.fixture.commit))
        self.assertEqual((base, head), (BASE, HEAD) if self.fixture.is_pr else (None, None))
        self.assertNotIn("GH_TOKEN", os.environ)
        self.assertNotEqual(directory, self.directory)
        self.assertEqual(directory.stat().st_mode & 0o777, 0o700)
        return self.verify(lane, commit, directory, base, head, now=NOW, current=current,
                           reviewed_commit=reviewed_commit)

    def collect(self, **kwargs):
        fixture = self.fixture
        fixture.write()
        with patch.dict(os.environ, {"GH_TOKEN": "synthetic-token"}), \
                patch.object(proof, "datetime") as clock, \
                patch.object(proof, "api", side_effect=self.api), \
                patch.object(proof, "_download", side_effect=self.download), \
                patch.object(proof, "fetch", return_value=fixture.commit) as fetch, \
                patch.object(verifier, "merge_parents", return_value=[fixture.commit, BASE, HEAD]), \
                patch.object(verifier, "verify", side_effect=self.verify_fixture):
            clock.now.return_value = NOW
            try:
                result = proof.proof(fixture.run, fixture.lane, **kwargs)
            finally:
                self.assertEqual(os.environ["GH_TOKEN"], "synthetic-token")
                for directory in self.verified_dirs:
                    self.assertFalse(directory.exists())
        if not kwargs:
            fetch.assert_called_once_with(fixture.commit)
        return result


class ProofTests(ProofFixture, unittest.TestCase):
    def test_historical_pr_uses_checkout_and_returns_exact_verified_results(self):
        fixture = self.prepare()
        result = self.collect()
        self.assertEqual(result, {
            "commit": fixture.commit, "tree": fixture.manifest["tree"], "job_id": self.job_id,
            "images": fixture.manifest["images"],
            "cases": {
                name: [[case["id"], case["outcome"]] for case in suite["cases"]]
                for name, suite in fixture.manifest["suites"].items()
            },
        })
        self.assertCountEqual(self.downloads, [
            (f"actions/jobs/{self.job_id}/logs", 64 * verifier.MIB),
            ("actions/artifacts/345/zip", verifier.MIB),
            ("actions/artifacts/456/zip", 8 * verifier.MIB),
        ])

    def test_rejects_historical_develop_push_on_first_attempt_and_rerun(self):
        for lane in ("26", "27"):
            for attempt in (1, 2):
                fixture = self.prepare(lane, "push", attempt)
                for inputs in ({}, {"commit": fixture.commit}):
                    with self.subTest(lane=lane, attempt=attempt, inputs=inputs):
                        with self.assertRaises(ValueError):
                            self.collect(**inputs)
                        self.assertEqual(self.downloads, [])
                        self.assertEqual(self.verified_dirs, [])

    def test_historical_pr_cannot_resolve_to_develop(self):
        self.prepare()
        self.pr["base"]["ref"] = "develop"
        with self.assertRaises(ValueError):
            self.collect()

    def test_reviewed_policy_can_only_be_read_with_exact_explicit_parents(self):
        fixture = self.prepare("27")
        inputs = {"commit": fixture.commit, "base": BASE, "head": HEAD}
        with patch.object(proof.evidence, "_git", side_effect=different_trusted_policy):
            with self.assertRaises(ValueError):
                self.collect(**inputs)
            with self.assertRaises(ValueError):
                self.collect(**inputs, reviewed_commit=BASE)
            with self.assertRaises(ValueError):
                self.collect(reviewed_commit=fixture.commit)
            with self.assertRaises(ValueError):
                self.collect(**dict(inputs, base=HEAD, head=BASE), reviewed_commit=fixture.commit)
            result = self.collect(**inputs, reviewed_commit=fixture.commit)
            self.assertEqual(result["commit"], fixture.commit)

    def test_current_pr_uses_supplied_merge_identity(self):
        fixture = self.prepare("27")
        self.assertEqual(
            self.collect(commit=fixture.commit, base=BASE, head=HEAD)["commit"],
            fixture.commit,
        )

    def test_dispatch_proof_returns_full_lane_27_results(self):
        fixture = self.prepare("27", "workflow_dispatch")
        result = self.collect(commit=fixture.commit)
        self.assertEqual(result["commit"], fixture.commit)
        self.assertEqual(result["images"], {})
        self.assertEqual(set(result["cases"]), {"full"})

    def test_dispatch_uses_only_an_explicit_main_commit_without_pr_parents(self):
        fixture = self.prepare("26", "workflow_dispatch")
        self.assertEqual(self.collect(commit=fixture.commit)["commit"], fixture.commit)
        for inputs in ({}, {"commit": BASE}, {"commit": fixture.commit, "base": BASE, "head": HEAD}):
            with self.subTest(inputs=inputs), self.assertRaises(ValueError):
                self.collect(**inputs)
        fixture.run["head_branch"] = "develop"
        with self.assertRaises(ValueError):
            self.collect(commit=fixture.commit)

    def test_rejects_historical_pr_when_git_objects_or_pr_identity_disagree(self):
        for defect in ("remote tree", "remote parents", "fork", "ambiguous owner PR"):
            with self.subTest(defect=defect):
                self.prepare()
                if defect == "remote tree":
                    self.commit_record["tree"]["sha"] = HEAD
                elif defect == "remote parents":
                    self.commit_record["parents"].reverse()
                elif defect == "fork":
                    self.pr["head"]["repo"] = {"id": 1}
                else:
                    self.prs.append({**self.pr, "number": 100})
                with self.assertRaises(ValueError):
                    self.collect()

    def test_rejects_changed_attempt_and_carried_job(self):
        for defect in ("attempt moved", "job carried over", "duplicate job"):
            with self.subTest(defect=defect):
                fixture = self.prepare("27", "workflow_dispatch")
                if defect == "attempt moved":
                    self.run_after["run_attempt"] += 1
                elif defect == "job carried over":
                    fixture.job["run_attempt"] -= 1
                else:
                    self.extra_jobs.append({**fixture.job, "id": self.job_id + 1})
                with self.assertRaises(ValueError):
                    self.collect(commit=fixture.commit)

    def test_expired_oversized_and_malformed_archives_never_produce_a_proof(self):
        for defect in ("expired", "oversized", "malformed"):
            with self.subTest(defect=defect):
                fixture = self.prepare("27", "workflow_dispatch")
                if defect == "expired":
                    fixture.artifacts["evidence"]["expired"] = True
                elif defect == "oversized":
                    fixture.artifacts["evidence"]["size_in_bytes"] = verifier.MIB + 1
                else:
                    fixture.set_archive("evidence", zip_bytes([("evidence.json", b"{")]))
                with self.assertRaises(ValueError):
                    self.collect(commit=fixture.commit)
                if defect != "malformed":
                    self.assertEqual([path for path, _ in self.downloads],
                                     [f"actions/jobs/{self.job_id}/logs"])


if __name__ == "__main__":
    unittest.main()
