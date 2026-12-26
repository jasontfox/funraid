import contextlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import unittest
from unittest.mock import patch

import pilot_readback as pilot


BUILD_ID = "c6e861e2-0579-4732-b313-ebc46d16b735"
NOTES_PATH = Path("release-notes/0.25.1.md")
WORKFLOW_PATH = Path(".github/workflows/pilot-readback.yml")


class PilotTests(unittest.TestCase):
    def run_pilot(self):
        stdout = io.StringIO()
        stderr = io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            status = pilot.main()
        return status, json.loads(stdout.getvalue()), stderr.getvalue()

    def test_pins_exact_build_and_verifies_unchanged_tagged_notes(self):
        result = {
            "build_id": BUILD_ID, "processing": "valid",
            "notes": "verified", "group_availability": "verified",
        }

        def verify(api, budget, version, number, text, report, *, expected_build_id):
            self.assertIs(api, apple.return_value)
            apple.assert_called_once_with(budget, read_only=True)
            self.assertEqual((version, number, expected_build_id), ("0.25.1", "1079", BUILD_ID))
            self.assertEqual(text, NOTES_PATH.read_bytes().decode("utf-8").removesuffix("\n"))
            report.update(result)

        with patch.object(pilot, "Apple") as apple, patch.object(pilot, "verify", side_effect=verify):
            status, report, stderr = self.run_pilot()
        self.assertEqual(status, 0)
        self.assertEqual(stderr, "")
        self.assertEqual(report, {
            "version": "0.25.1", "build_number": "1079", "tester_receipt": "unconfirmed", **result,
        })

    def test_changed_notes_refused_before_apple_transport(self):
        with patch.object(Path, "read_bytes", return_value=b"REDACT_CHANGED_NOTES\n"):
            with patch.object(pilot, "Apple") as apple:
                status, report, stderr = self.run_pilot()
        self.assertEqual(status, 1)
        self.assertEqual(report["notes"], "unconfirmed")
        self.assertEqual(stderr, "The tagged release notes digest did not match.\n")
        apple.assert_not_called()

    def test_incomplete_and_wrong_identity_reports_fail(self):
        for field, value in (
            ("build_id", "wrong"), ("processing", "unconfirmed"),
            ("notes", "unconfirmed"), ("group_availability", "unconfirmed"),
        ):
            with self.subTest(field=field):
                result = {
                    "build_id": BUILD_ID, "processing": "valid",
                    "notes": "verified", "group_availability": "verified",
                }
                result[field] = value
                with patch.object(pilot, "Apple"), patch.object(pilot, "verify") as verify:
                    verify.side_effect = lambda *args, **kwargs: args[5].update(result)
                    status, report, stderr = self.run_pilot()
                self.assertEqual(status, 1)
                self.assertEqual(report["tester_receipt"], "unconfirmed")
                self.assertEqual(stderr, "The accepted TestFlight pilot was not verified.\n")


class WorkflowTests(unittest.TestCase):
    def setUp(self):
        self.workflow = WORKFLOW_PATH.read_text()
        self.header, self.steps = self.workflow.split("    steps:\n")

    def test_workflow_security_guards(self):
        self.assertRegex(self.header, r"(?m)^on:\n  workflow_dispatch:\n\n")
        self.assertRegex(self.header, r"(?m)^permissions:\n  contents: read\n\n")
        condition = self.header.split("    if: >-\n")[1].split("    runs-on:")[0]
        self.assertEqual(" ".join(condition.split()), " && ".join((
            "github.event_name == 'workflow_dispatch'",
            "github.repository == 'jasontfox/funraid'",
            "github.actor == 'jasontfox'",
            "github.triggering_actor == 'jasontfox'",
            "github.ref == 'refs/heads/develop'",
            "github.ref_protected",
            "github.run_attempt == '1'",
        )))
        self.assertIn("    runs-on: ubuntu-latest\n", self.header)
        self.assertIn("    timeout-minutes: 25\n", self.header)
        self.assertIn("    environment: testflight\n", self.header)
        self.assertNotIn("secrets.", self.header)

    def split_steps(self):
        return re.split(r"(?m)^      - ", self.steps)[1:]

    def test_checkout_tip_and_secret_scoping(self):
        checkout, tip, readback = self.split_steps()
        self.assertIn("uses: actions/checkout@df4cb1c069e1874edd31b4311f1884172cec0e10", checkout)
        self.assertIn("ref: ${{ github.sha }}", checkout)
        self.assertIn("persist-credentials: false", checkout)
        self.assertIn("GH_TOKEN: ${{ github.token }}", tip)
        self.assertIn("gh api repos/jasontfox/funraid/branches/develop", tip)
        self.assertIn("select(.protected == true) | .commit.sha", tip)
        self.assertNotIn("secrets.", checkout + tip)
        expected = {"APP_STORE_CONNECT_KEY_BASE64", "APP_STORE_CONNECT_KEY_ID",
                    "APP_STORE_CONNECT_ISSUER_ID"}
        self.assertEqual(set(re.findall(r"secrets\.([A-Z0-9_]+)", readback)), expected)
        for secret in expected:
            self.assertIn(f"{secret}: ${{{{ secrets.{secret} }}}}", readback)
        self.assertIn("run: python3 -B .github/scripts/pilot_readback.py", readback)
        self.assertNotIn("if:", self.steps)
        self.assertNotIn("continue-on-error:", self.workflow)

    def test_tip_guard_rejects_mismatch_missing_tip_and_lookup_failure(self):
        _, tip, _ = self.split_steps()
        command = "\n".join(line.strip() for line in tip.split("run: |\n")[1].splitlines())
        for output, status, accepted in (
            ("expected", "0", True), ("old", "0", False),
            ("", "0", False), ("expected", "1", False),
        ):
            with self.subTest(output=output, status=status):
                fake_gh = 'gh() { printf "%s\\n" "$FAKE_TIP"; return "$FAKE_STATUS"; }'
                env = dict(os.environ, GITHUB_SHA="expected", FAKE_TIP=output, FAKE_STATUS=status)
                result = subprocess.run(["bash", "-e", "-c", fake_gh + "\n" + command],
                                        env=env, capture_output=True)
                self.assertEqual(result.returncode == 0, accepted)
