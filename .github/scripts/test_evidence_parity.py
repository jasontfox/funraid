"""Offline tests for the temporary integrated iOS 26 comparison."""

import importlib.util
from pathlib import Path
import re
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import verify_evidence as verifier
from test_evidence_verifier import ATTEMPT, BASE, HEAD, NOW, RUN, Fixture


STANDALONE_PATH = ".github/workflows/ios-26-tests.yml"
INTEGRATED_PATH = ".github/workflows/internal-testflight.yml"
STANDALONE_JOB = "iOS 26 simulator tests"
INTEGRATED_JOB = "Integrated iOS 26 simulator tests"
STANDALONE_ID = 467233936
INTEGRATED_ID = 456963401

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

    def verify(self, fixture, integrated26):
        fixture.write()
        with patch.object(verifier, "merge_parents", return_value=[fixture.commit, BASE, HEAD]):
            return verifier.verify(
                fixture.lane, fixture.commit, fixture.directory, BASE, HEAD,
                now=NOW, integrated26=integrated26,
            )

    def integrated_fixture(self):
        fixture = Fixture(self.directory)
        fixture.run.update(workflow_id=INTEGRATED_ID, path=INTEGRATED_PATH)
        fixture.job["name"] = INTEGRATED_JOB
        fixture.manifest.update(workflow=INTEGRATED_PATH, job="test26")
        fixture.set_manifest()
        return fixture

    def test_each_layout_requires_its_own_mode(self):
        for fixture, integrated26 in [
            (Fixture(self.directory), False), (self.integrated_fixture(), True),
        ]:
            with self.subTest(integrated26=integrated26):
                self.assertEqual(self.verify(fixture, integrated26), (RUN, ATTEMPT))
                with self.assertRaises(ValueError):
                    self.verify(fixture, not integrated26)

    def test_integrated_mode_requires_lane_26(self):
        with self.assertRaises(ValueError):
            self.verify(Fixture(self.directory, "27"), True)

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
                fixture = self.integrated_fixture()
                getattr(fixture, record)[field] = crossed
                if record == "manifest":
                    fixture.set_manifest()
                with self.assertRaises(ValueError):
                    self.verify(fixture, True)

    def test_rejects_crossed_artifact_identities(self):
        for kind in ("evidence", "images"):
            for field, crossed in [
                ("id", 999), ("workflow_run", {"id": RUN + 1}), ("name", "simulator-26-1"),
            ]:
                with self.subTest(kind=kind, field=field):
                    fixture = self.integrated_fixture()
                    fixture.artifacts[kind][field] = crossed
                    with self.assertRaises(ValueError):
                        self.verify(fixture, True)


class RerunHistoryTests(unittest.TestCase):
    def setUp(self):
        self.test_job = self.job(rerun.TEST_JOB, conclusion="success", runner_id=1)
        self.skipped_job = self.job(INTEGRATED_JOB)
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

    def test_accepts_skipped_compatibility_job_with_existing_history(self):
        self.check([self.test_job])
        self.check([self.test_job, self.upload_job])
        self.check([self.test_job, self.skipped_job])
        self.check([self.test_job, self.skipped_job, self.upload_job])
        self.skipped_job["runner_id"] = 0
        self.check([self.test_job, self.skipped_job, self.upload_job])

    def test_rejects_executed_or_malformed_compatibility_job(self):
        for fields in [
            {"conclusion": "success"}, {"runner_id": 123}, {"status": "in_progress"},
            {"runner_id": False}, {"runner_id": 0.0}, {"runner_id": "0"},
            {"head_sha": BASE}, {"run_id": RUN + 1},
            {"steps": [{"name": "Check evidence fixtures", "conclusion": "success"}]},
            {"steps": None}, {"steps": {}}, {"steps": ""},
        ]:
            with self.subTest(fields=fields):
                with self.assertRaises(ValueError):
                    self.check([self.test_job, {**self.skipped_job, **fields}, self.upload_job])

    def test_rejects_incomplete_unexpected_or_duplicate_history(self):
        for jobs, count in [
            ([self.test_job, self.skipped_job], 3),
            ([self.test_job, self.job("Unexpected simulator tests")], 2),
            ([self.test_job, self.skipped_job, self.skipped_job], 3),
        ]:
            with self.subTest(jobs=jobs, count=count):
                with self.assertRaises(ValueError):
                    self.check(jobs, total_count=count)

    def test_skipped_compatibility_job_cannot_override_upload_guard(self):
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
                    self.check([self.test_job, self.skipped_job, upload])
        upload = {
            **self.upload_job, "conclusion": "failure", "runner_id": 1,
            "steps": [{**upload_step, "conclusion": "skipped"}],
        }
        self.check([self.test_job, self.skipped_job, upload])


class WorkflowStepsTests(unittest.TestCase):
    def test_integrated_steps_match_standalone_workflow(self):
        root = Path(__file__).resolve().parents[2]

        def steps(path, job_key):
            workflow = (root / path).read_text(encoding="utf-8")
            job = re.search(rf"^  {job_key}:\n(.*?)(?=^  \S|\Z)", workflow, re.M | re.S)
            self.assertIsNotNone(job, job_key)
            _, marker, body = job[1].partition("\n    steps:\n")
            self.assertTrue(marker)
            return body.rstrip("\n")

        self.assertEqual(steps(INTEGRATED_PATH, "test26"), steps(STANDALONE_PATH, "test"))


if __name__ == "__main__":
    unittest.main()
