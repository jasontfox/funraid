"""Exercise active simulator proof acquisition against synthetic GitHub records."""

from copy import deepcopy
import unittest

from test_evidence_shadow_proof import ProofFixture
from test_evidence_verifier import ATTEMPT, BASE, HEAD, RUN


class CurrentProofTests(ProofFixture, unittest.TestCase):
    def active_fixture(self, lane, event):
        fixture = self.prepare(lane, event)
        fixture.run.update(status="in_progress", conclusion=None)
        self.run_after = deepcopy(fixture.run)
        return fixture

    def test_active_run_requires_current_identity(self):
        fixture = self.active_fixture("27", "pull_request")
        identity = {"commit": fixture.commit, "base": BASE, "head": HEAD}
        with self.assertRaises(ValueError):
            self.collect(**identity)
        self.assertEqual(self.downloads, [])
        self.assertEqual(self.collect(**identity, current=(RUN, ATTEMPT))["job_id"], self.job_id)

    def test_active_and_historical_ios_26_pr_return_same_screenshots(self):
        fixture = self.active_fixture("26", "pull_request")
        result = self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=(RUN, ATTEMPT))
        self.assertEqual(result["images"], fixture.manifest["images"])
        self.prepare("26")
        self.assertEqual(self.collect(), result)

    def test_invalid_current_identity_is_rejected_before_downloads(self):
        fixture = self.active_fixture("27", "pull_request")
        for current in ((RUN + 1, ATTEMPT), (RUN, ATTEMPT + 1), (RUN, True),
                        (RUN, float(ATTEMPT)), (RUN, 0), [RUN, ATTEMPT], (RUN,)):
            with self.subTest(current=current), self.assertRaises(ValueError):
                self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=current)
        with self.assertRaises(ValueError):
            self.collect(current=(RUN, ATTEMPT))
        self.assertEqual(self.downloads, [])

    def test_current_proof_requires_explicit_active_status_and_null_conclusion(self):
        for status, conclusion in (("completed", "success"), ("queued", None),
                                   ("in_progress", "failure")):
            with self.subTest(status=status, conclusion=conclusion), self.assertRaises(ValueError):
                fixture = self.active_fixture("27", "pull_request")
                fixture.run.update(status=status, conclusion=conclusion)
                self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=(RUN, ATTEMPT))
        fixture = self.active_fixture("27", "pull_request")
        del fixture.run["conclusion"]
        with self.assertRaises(ValueError):
            self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=(RUN, ATTEMPT))

    def test_active_run_still_requires_original_successful_job_and_steps(self):
        for defect in ("carried job", "failed step"):
            with self.subTest(defect=defect), self.assertRaises(ValueError):
                fixture = self.active_fixture("27", "pull_request")
                if defect == "carried job":
                    fixture.job["run_attempt"] -= 1
                else:
                    fixture.steps[2]["conclusion"] = "failure"
                self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=(RUN, ATTEMPT))

    def test_active_run_that_changes_during_acquisition_is_rejected(self):
        fixture = self.active_fixture("27", "pull_request")
        self.run_after["run_attempt"] += 1
        with self.assertRaises(ValueError):
            self.collect(commit=fixture.commit, base=BASE, head=HEAD, current=(RUN, ATTEMPT))
