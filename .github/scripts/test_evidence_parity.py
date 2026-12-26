"""Offline tests for the integrated simulator workflow."""

import importlib.util
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import verify_evidence as verifier
from test_evidence_verifier import ATTEMPT, BASE, HEAD, NOW, RUN, Fixture


STANDALONE_PATH = ".github/workflows/ios-26-tests.yml"
STANDALONE_JOB = "iOS 26 simulator tests"
INTEGRATED_JOB = "Integrated iOS 26 simulator tests"
STANDALONE_ID = 467233936

spec = importlib.util.spec_from_file_location(
    "testflight_rerun", Path(__file__).with_name("testflight-rerun.py"),
)
rerun = importlib.util.module_from_spec(spec)
spec.loader.exec_module(rerun)


class EvidenceParityTests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)

    def verify(self, fixture):
        fixture.write()
        with patch.object(verifier, "merge_parents", return_value=[fixture.commit, BASE, HEAD]):
            return verifier.verify(
                fixture.lane, fixture.commit, fixture.directory, BASE, HEAD,
                now=NOW,
            )

    def test_accepts_both_integrated_lanes(self):
        for lane in ("26", "27"):
            with self.subTest(lane=lane):
                fixture = Fixture(self.directory, lane)
                self.assertEqual(self.verify(fixture), (RUN, ATTEMPT))

    def test_rejects_complete_standalone_proof(self):
        fixture = Fixture(self.directory)
        fixture.run.update(workflow_id=STANDALONE_ID, path=STANDALONE_PATH)
        fixture.job["name"] = STANDALONE_JOB
        fixture.manifest.update(workflow=STANDALONE_PATH, job="test")
        fixture.set_manifest()
        with self.assertRaises(ValueError):
            self.verify(fixture)

    def test_rejects_crossed_integrated_identities(self):
        for record, field, crossed in [
            ("run", "workflow_id", STANDALONE_ID),
            ("run", "path", STANDALONE_PATH),
            ("run", "event", "push"),
            ("run", "run_attempt", ATTEMPT + 1),
            ("job", "name", STANDALONE_JOB),
            ("job", "run_attempt", ATTEMPT - 1),
            ("manifest", "workflow", STANDALONE_PATH),
            ("manifest", "job", "test"),
            ("manifest", "event", "workflow_dispatch"),
            ("manifest", "attempt", ATTEMPT - 1),
        ]:
            with self.subTest(record=record, field=field):
                fixture = Fixture(self.directory)
                getattr(fixture, record)[field] = crossed
                if record == "manifest":
                    fixture.set_manifest()
                with self.assertRaises(ValueError):
                    self.verify(fixture)

    def test_rejects_crossed_artifact_identities(self):
        for kind in ("evidence", "images"):
            for field, crossed in [
                ("id", 999), ("workflow_run", {"id": RUN + 1}), ("name", "simulator-26-1"),
            ]:
                with self.subTest(kind=kind, field=field):
                    fixture = Fixture(self.directory)
                    fixture.artifacts[kind][field] = crossed
                    with self.assertRaises(ValueError):
                        self.verify(fixture)


class RerunHistoryTests(unittest.TestCase):
    def setUp(self):
        self.test_job = self.job(rerun.TEST_JOB, conclusion="success", runner_id=1)
        self.skipped_jobs = [
            self.job(name) for name in (
                INTEGRATED_JOB, "Select simulator coverage", "Verify simulator coverage",
            )
        ]
        self.upload_job = self.job(rerun.UPLOAD_JOB)

    def job(self, name, **fields):
        return {
            "name": name, "run_id": RUN, "head_sha": HEAD, "status": "completed",
            "conclusion": "skipped", "runner_id": None, "steps": [], **fields,
        }

    def check(self, jobs, total_count=None):
        history = {"jobs": jobs, "total_count": len(jobs) if total_count is None else total_count}
        with patch.object(rerun, "github_api", return_value=history) as api:
            rerun.check_attempt(RUN, HEAD, ATTEMPT - 1)
        api.assert_called_once_with(f"actions/runs/{RUN}/attempts/{ATTEMPT - 1}/jobs?per_page=100")

    def test_accepts_skipped_dispatch_jobs_with_existing_history(self):
        self.check([self.test_job])
        self.check([self.test_job, self.upload_job])
        self.check([self.test_job, self.skipped_jobs[0]])
        self.check([self.test_job, *self.skipped_jobs, self.upload_job])
        self.check([
            self.test_job,
            *[{**job, "runner_id": 0} for job in self.skipped_jobs],
            self.upload_job,
        ])

    def test_rejects_executed_or_malformed_skipped_dispatch_job(self):
        malformed_fields = [
            {"conclusion": "success"}, {"runner_id": 123}, {"status": "in_progress"},
            {"runner_id": False}, {"runner_id": 0.0}, {"runner_id": "0"},
            {"head_sha": BASE}, {"run_id": RUN + 1},
            {"steps": [{"name": "Check evidence fixtures", "conclusion": "success"}]},
            {"steps": None}, {"steps": {}}, {"steps": ""},
        ]
        for job in self.skipped_jobs:
            for fields in malformed_fields:
                with self.subTest(name=job["name"], fields=fields):
                    with self.assertRaises(ValueError):
                        self.check([self.test_job, {**job, **fields}, self.upload_job])
            for field in ("status", "conclusion", "runner_id", "steps"):
                with self.subTest(name=job["name"], missing=field):
                    incomplete = job.copy()
                    del incomplete[field]
                    with self.assertRaises(KeyError):
                        self.check([self.test_job, incomplete, self.upload_job])

    def test_rejects_incomplete_unexpected_or_duplicate_history(self):
        for jobs, count in [
            ([self.test_job, *self.skipped_jobs], 5),
            ([self.test_job, self.job("Unexpected simulator tests")], 2),
            *[([self.test_job, job, job], 3) for job in self.skipped_jobs],
        ]:
            with self.subTest(jobs=jobs, count=count):
                with self.assertRaises(ValueError):
                    self.check(jobs, total_count=count)

    def test_skipped_dispatch_jobs_cannot_override_upload_guard(self):
        upload_step = {"name": rerun.UPLOAD_STEP, "status": "completed"}
        for conclusion, steps in [
            ("success", []),
            ("failure", [{**upload_step, "conclusion": "success"}]),
            ("failure", [{**upload_step, "conclusion": "failure"}]),
            ("failure", {}),
        ]:
            with self.subTest(conclusion=conclusion, steps=steps):
                upload = {**self.upload_job, "conclusion": conclusion, "steps": steps}
                with self.assertRaises(ValueError):
                    self.check([self.test_job, *self.skipped_jobs, upload])
        upload = {
            **self.upload_job, "conclusion": "failure", "runner_id": 1,
            "steps": [{**upload_step, "conclusion": "skipped"}],
        }
        self.check([self.test_job, *self.skipped_jobs, upload])


if __name__ == "__main__":
    unittest.main()
