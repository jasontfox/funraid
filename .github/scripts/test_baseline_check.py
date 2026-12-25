import tempfile
import unittest
from pathlib import Path

from baseline_check import check


FIRST = "FunraidTests.DockerClientTests/testStart"
SECOND = "FunraidTests.ActionButtonStyleTests/testAppearance"
SCHEME = """\
<Scheme>
    <TestAction>
        <Testables>
            <TestableReference skipped="{skipped}">
                <BuildableReference BlueprintName="FunraidTests"/>
            </TestableReference>
        </Testables>
    </TestAction>
</Scheme>
"""


class BaselineCheckTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.scheme = Path(directory.name) / "Funraid.xcscheme"
        self.scheme.write_text(SCHEME.format(skipped="NO"), encoding="utf-8")
        self.expected = [FIRST, SECOND]
        self.actual = [
            {"id": FIRST, "outcome": "passed", "seconds": 0},
            {"id": SECOND, "outcome": "passed", "seconds": 0.125},
        ]

    def test_success(self):
        check(self.scheme, self.expected, reversed(self.actual), "success")

    def test_equal_count_class_substitution(self):
        self.actual[1]["id"] = "FunraidTests.UnraidClientTests/testAppearance"
        with self.assertRaisesRegex(ValueError, "Case multiplicities differ"):
            check(self.scheme, self.expected, self.actual, "success")

    def test_skipped_target(self):
        self.scheme.write_text(SCHEME.format(skipped="YES"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "exactly one FunraidTests"):
            check(self.scheme, self.expected, self.actual, "success")

    def test_cancellation_with_passing_cases(self):
        with self.assertRaisesRegex(ValueError, "successful job"):
            check(self.scheme, self.expected, self.actual, "cancelled")

    def test_duplicate_case(self):
        self.actual.append(self.actual[0].copy())
        with self.assertRaisesRegex(ValueError, "Case multiplicities differ"):
            check(self.scheme, self.expected, self.actual, "success")

    def test_skipped_case(self):
        self.actual[0]["outcome"] = "skipped"
        with self.assertRaisesRegex(ValueError, "did not pass"):
            check(self.scheme, self.expected, self.actual, "success")

    def test_bad_duration(self):
        for bad_duration in (-0.01, float("nan"), float("inf"), "0", True, None):
            with self.subTest(duration=bad_duration):
                self.actual[0]["seconds"] = bad_duration
                with self.assertRaisesRegex(ValueError, "Invalid duration"):
                    check(self.scheme, self.expected, self.actual, "success")
