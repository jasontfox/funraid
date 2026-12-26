"""Offline tests of TestFlight dispatch history."""

from copy import deepcopy
from contextlib import redirect_stdout
import importlib.util
import io
import os
from pathlib import Path
import unittest
from unittest.mock import patch

from ci_shadow import REPOSITORY, WORKFLOW_ID, WORKFLOW_PATH
from verify_evidence import REPOSITORY_ID


spec = importlib.util.spec_from_file_location(
    "testflight_rerun", Path(__file__).with_name("testflight-rerun.py"),
)
history = importlib.util.module_from_spec(spec)
spec.loader.exec_module(history)
SHA = "a" * 40
RUN = 1000
PRIOR = 999
RUNS = f"actions/workflows/{WORKFLOW_ID}/runs?per_page=100&event=workflow_dispatch&head_sha={SHA}"
ENV = {
    "GITHUB_REPOSITORY": REPOSITORY, "GITHUB_REF": "refs/heads/main",
    "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_SHA": SHA,
    "GITHUB_REF_PROTECTED": "true", "GITHUB_WORKFLOW_SHA": SHA,
    "GITHUB_WORKFLOW_REF": f"{REPOSITORY}/{WORKFLOW_PATH}@refs/heads/main",
    "GITHUB_RUN_ID": str(RUN), "GITHUB_RUN_ATTEMPT": "1",
}
SKIPPED_UPLOAD_STEP = {"name": history.UPLOAD_STEP, "status": "completed", "conclusion": "skipped"}
DATA_ERRORS = (ValueError, KeyError, TypeError)


def run(identifier, latest=1, **fields):
    repository = {"id": REPOSITORY_ID, "full_name": REPOSITORY}
    current = identifier == RUN
    return {
        "id": identifier, "run_attempt": latest, "head_sha": SHA, "head_branch": "main",
        "workflow_id": WORKFLOW_ID, "path": WORKFLOW_PATH, "event": "workflow_dispatch",
        "repository": repository, "head_repository": repository,
        "status": "in_progress" if current else "completed",
        "conclusion": None if current else "success", **fields,
    }


def jobs(identifier, attempt):
    return {
        name: {
            "id": job_id, "name": name, "run_id": identifier, "run_attempt": attempt,
            "head_sha": SHA, "status": "completed", "conclusion": "skipped",
            "steps": [], "runner_id": None,
        }
        for job_id, name in enumerate(sorted(history.JOBS), 1)
    }


def collection(field, records, **metadata):
    return {field: records, "total_count": len(records), **metadata}


class HistoryTests(unittest.TestCase):
    def setUp(self):
        self.responses = {}
        self.requests = []
        self.put_runs(run(RUN))
        for mocked in (patch.object(history, "api", side_effect=self.respond),
                       patch.object(history, "branch_tip", return_value=SHA)):
            mocked.start()
            self.addCleanup(mocked.stop)

    def respond(self, path):
        self.requests.append(path)
        return deepcopy(self.responses[path])

    def put_runs(self, *runs, **metadata):
        self.responses[RUNS] = collection("workflow_runs", list(runs), **metadata)

    def put_jobs(self, identifier, attempt, records, **metadata):
        path = f"actions/runs/{identifier}/attempts/{attempt}/jobs?per_page=100"
        self.responses[path] = collection("jobs", list(records), **metadata)
        return path

    def check(self, attempt=1):
        history.check_history({**ENV, "GITHUB_RUN_ATTEMPT": str(attempt)})

    def test_first_live_attempt_checks_history_twice(self):
        self.check()
        self.assertEqual(self.requests, [RUNS, RUNS])

    def test_main_reads_environment_and_reports_success(self):
        output = io.StringIO()
        with patch.dict(os.environ, ENV, clear=True), redirect_stdout(output):
            history.main()
        self.assertIn("Verified that no prior dispatch attempt", output.getvalue())

    def test_full_retry_checks_current_and_other_attempts(self):
        self.put_runs(run(RUN, 3), run(PRIOR, 2))
        paths = []
        for identifier in (RUN, PRIOR):
            for attempt in (1, 2):
                records = jobs(identifier, attempt)
                if attempt == 2:
                    records[history.UPLOAD_JOB].update(
                        conclusion="cancelled" if identifier == RUN else "failure",
                        runner_id=42, steps=[SKIPPED_UPLOAD_STEP],
                    )
                paths.append(self.put_jobs(identifier, attempt, records.values()))
        self.check(attempt=3)
        self.assertEqual(self.requests, [RUNS, *paths, RUNS])

    def test_refuses_wrong_ref_and_workflow_revision(self):
        for changes, error in [
            ({"GITHUB_REF": "refs/heads/develop"}, "history_environment"),
            ({"GITHUB_WORKFLOW_SHA": "b" * 40}, "history_workflow_revision"),
        ]:
            with self.subTest(changes=changes), self.assertRaisesRegex(ValueError, error):
                history.check_history({**ENV, **changes})

    def test_refuses_main_tip_movement(self):
        with patch.object(history, "branch_tip", side_effect=[SHA, "b" * 40]):
            with self.assertRaisesRegex(ValueError, "history_main_tip"):
                self.check()

    def test_refuses_simultaneous_requests(self):
        for status in ("queued", "waiting", "requested", "in_progress", "pending"):
            with self.subTest(status=status):
                self.put_runs(run(RUN), run(PRIOR, status=status, conclusion=None))
                with self.assertRaises(ValueError):
                    self.check()

    def test_refuses_missing_or_malformed_run_history(self):
        for records, metadata in [
            ([run(RUN)], {"total_count": 101}),
            ([run(RUN)], {"total_count": True}),
            ([run(RUN, 2)], {}),
            ([run(PRIOR)], {}),
            ([run(RUN), run(RUN)], {}),
            ([run(RUN), run(PRIOR, latest=True)], {}),
            ([run(RUN), run(PRIOR, head_sha="b" * 40)], {}),
            ([run(RUN), run(PRIOR, head_branch="develop")], {}),
        ]:
            with self.subTest(records=records, metadata=metadata):
                self.put_runs(*records, **metadata)
                with self.assertRaises(DATA_ERRORS):
                    self.check()

    def test_refuses_partial_rerun_and_malformed_jobs(self):
        self.put_runs(run(RUN, 2))
        complete = jobs(RUN, 1)
        upload = complete[history.UPLOAD_JOB]
        for records, metadata in [
            ([upload], {}),
            (list(complete.values()), {"total_count": 7}),
            ([*complete.values(), upload], {}),
            ([{**job, "id": upload["id"]} for job in complete.values()], {}),
            ([{**job, "run_attempt": True} for job in complete.values()], {}),
            ([{**job, "run_attempt": 2} for job in complete.values()], {}),
            ([{**job, "run_id": PRIOR} for job in complete.values()], {}),
            ([{**job, "head_sha": "b" * 40} for job in complete.values()], {}),
            ([{**job, "status": "in_progress"} for job in complete.values()], {}),
            ([{**job, "conclusion": []} for job in complete.values()], {}),
        ]:
            with self.subTest(records=records, metadata=metadata):
                self.put_jobs(RUN, 1, records, **metadata)
                with self.assertRaises(DATA_ERRORS):
                    self.check(attempt=2)

    def test_refuses_metadata_execution_or_malformed_skip(self):
        self.put_runs(run(RUN), run(PRIOR))
        for changes in [
            {"conclusion": "success"}, {"runner_id": False}, {"runner_id": 1},
            {"steps": [{}]}, {"steps": None},
        ]:
            with self.subTest(changes=changes):
                records = jobs(PRIOR, 1)
                records[history.CONFIRM_JOB].update(changes)
                self.put_jobs(PRIOR, 1, records.values())
                with self.assertRaises(DATA_ERRORS):
                    self.check()

    def test_refuses_any_possible_prior_upload(self):
        self.put_runs(run(RUN), run(PRIOR))
        for changes in [
            {"conclusion": "success"}, {"conclusion": "failure"}, {"runner_id": 1},
            {"conclusion": "cancelled", "steps": [SKIPPED_UPLOAD_STEP] * 2},
            {"conclusion": "failure", "steps": [{**SKIPPED_UPLOAD_STEP, "conclusion": "success"}]},
            {"conclusion": "failure", "steps": [{**SKIPPED_UPLOAD_STEP, "conclusion": "failure"}]},
            {"conclusion": "failure", "steps": [{**SKIPPED_UPLOAD_STEP, "status": "in_progress"}]},
            {"conclusion": "timed_out", "steps": [SKIPPED_UPLOAD_STEP]},
            {"conclusion": "failure", "steps": [{"name": "Malformed"}, SKIPPED_UPLOAD_STEP]},
        ]:
            with self.subTest(changes=changes):
                records = jobs(PRIOR, 1)
                records[history.UPLOAD_JOB].update(changes)
                self.put_jobs(PRIOR, 1, records.values())
                with self.assertRaises(DATA_ERRORS):
                    self.check()

    def test_refuses_history_change_during_verification(self):
        with patch.object(history, "api", side_effect=[
            collection("workflow_runs", [run(RUN)]),
            collection("workflow_runs", [run(RUN), run(PRIOR)]),
        ]):
            with self.assertRaises(ValueError):
                self.check()


if __name__ == "__main__":
    unittest.main()
