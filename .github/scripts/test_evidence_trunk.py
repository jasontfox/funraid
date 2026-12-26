"""Offline checks of the trunk workflow and release build floor."""

import os
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
import unittest


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/internal-testflight.yml"
PREFLIGHT = ROOT / ".github/scripts/internal-testflight.sh"


class TrunkTests(unittest.TestCase):
    def test_trigger_and_dispatch_inputs(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        triggers = workflow.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertTrue(triggers.startswith(
            "  pull_request:\n    branches: [main]\n  workflow_dispatch:\n    inputs:\n"
        ))
        inputs = {}
        for name, fields in re.findall(r"^      (\w+):\n((?:        [^\n]+\n)+)", triggers, re.M):
            inputs[name] = dict(
                line.strip().split(": ", 1) for line in fields.splitlines()
                if not line.strip().startswith("description: ")
            )
        self.assertEqual(inputs, {
            "commit": {"required": "true", "type": "string"},
            "version": {"required": "true", "type": "string"},
            "source_run": {"default": "''", "type": "string"},
            "dry_run": {"required": "true", "default": "true", "type": "boolean"},
            "dry_run_id": {"default": "''", "type": "string"},
        })
        self.assertEqual(re.findall(r"^  (\w+):", triggers, re.M),
                         ["pull_request", "workflow_dispatch"])
        self.assertIn("'funraid-internal-testflight'", workflow)
        self.assertIn("  cancel-in-progress: false\n  queue: max\n", workflow)

    def test_credentials_require_exact_main_and_live_dispatch(self):
        workflow = WORKFLOW.read_text(encoding="utf-8")
        self.assertNotIn("refs/heads/develop", workflow)
        for name in ("upload", "confirm"):
            with self.subTest(name=name):
                job = re.search(rf"^  {name}:\n((?:    [^\n]*\n|\n)+)", workflow, re.M)[1]
                condition = job.split("    if: >-\n", 1)[1].split("}}", 1)[0]
                for term in ("github.repository == 'jasontfox/funraid'",
                             "github.actor == 'jasontfox'",
                             "github.triggering_actor == 'jasontfox'",
                             "github.ref == 'refs/heads/main'", "github.ref_protected",
                             "vars.TESTFLIGHT_UPLOAD_ENABLED == 'true'",
                             "github.event_name == 'workflow_dispatch'",
                             "github.event.inputs.dry_run == 'false'", "inputs.dry_run == false"):
                    self.assertIn(term, condition)
                self.assertNotIn("||", condition)
                self.assertIn("    environment: testflight\n", job)
        self.assertIn("test \"$GITHUB_REF\" = refs/heads/main", workflow)
        self.assertIn("delivery.py confirm", workflow)

    def test_shell_build_floor(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            for name, version in (("xcodebuild", "Build version 27B52"), ("xcrun", "27.2")):
                command = directory / name
                command.write_text(f"#!/bin/sh\nprintf '%s\\n' '{version}'\n", encoding="utf-8")
                command.chmod(0o700)
            env = {**os.environ, "RUNNER_TEMP": temporary,
                   "PATH": str(directory) + os.pathsep + os.environ["PATH"]}
            for number in ("34", "79", "80"):
                with self.subTest(number=number):
                    result = subprocess.run(
                        ["bash", str(PREFLIGHT), "preflight"], capture_output=True, text=True,
                        env={**env, "GITHUB_RUN_NUMBER": number},
                    )
                    if number == "80":
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertIn("Intended internal TestFlight build 1080", result.stdout)
                    else:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertIn("build floor of 1079", result.stderr)


if __name__ == "__main__":
    unittest.main()
