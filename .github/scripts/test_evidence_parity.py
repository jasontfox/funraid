"""Offline tests for the integrated simulator workflow."""

from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import verify_evidence as verifier
from test_evidence_verifier import ATTEMPT, BASE, HEAD, NOW, RUN, Fixture


STANDALONE_PATH = ".github/workflows/ios-26-tests.yml"
STANDALONE_JOB = "iOS 26 simulator tests"
STANDALONE_ID = 467233936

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


if __name__ == "__main__":
    unittest.main()
