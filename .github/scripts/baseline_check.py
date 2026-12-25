"""Check a simulator result against the reviewed baseline case inventory."""

import math
import re
import xml.etree.ElementTree as ET
from collections import Counter
from collections.abc import Mapping


CASE_ID = re.compile(r"FunraidTests\.[A-Za-z_]\w*/[A-Za-z_]\w*")


def check(scheme, expected, actual, outcome):
    """Validate the shared scheme and one suite result, or raise ValueError."""
    if outcome != "success":
        raise ValueError(f"Expected a successful job, got {outcome!r}")

    try:
        root = ET.parse(scheme).getroot()
    except (ET.ParseError, OSError) as error:
        raise ValueError("Cannot read the shared Xcode scheme") from error

    testables = root.findall("./TestAction/Testables/TestableReference")
    target = [
        testable
        for testable in testables
        if any(
            reference.get("BlueprintName") == "FunraidTests"
            for reference in testable.findall("BuildableReference")
        )
    ]
    if root.tag != "Scheme" or len(target) != 1 or target[0].get("skipped") != "NO":
        raise ValueError("The shared scheme must enable exactly one FunraidTests testable")

    expected_counts = Counter()
    for case_id in expected:
        if not isinstance(case_id, str) or not CASE_ID.fullmatch(case_id):
            raise ValueError(f"Invalid inventory case ID: {case_id!r}")
        expected_counts[case_id] += 1
    if not expected_counts:
        raise ValueError("The expected case inventory is empty")

    actual_counts = Counter()
    for row in actual:
        if not isinstance(row, Mapping):
            raise ValueError("Expected a case result mapping")
        case_id = row.get("id")
        if not isinstance(case_id, str) or not CASE_ID.fullmatch(case_id):
            raise ValueError(f"Invalid result case ID: {case_id!r}")
        if row.get("outcome") != "passed":
            raise ValueError(f"Case {case_id} did not pass")
        seconds = row.get("seconds")
        if (
            type(seconds) not in (int, float)
            or seconds < 0
            or (isinstance(seconds, float) and not math.isfinite(seconds))
        ):
            raise ValueError(f"Invalid duration for {case_id}: {seconds!r}")
        actual_counts[case_id] += 1

    if actual_counts != expected_counts:
        missing = dict(sorted((expected_counts - actual_counts).items()))
        extra = dict(sorted((actual_counts - expected_counts).items()))
        raise ValueError(f"Case multiplicities differ. Missing: {missing}. Extra: {extra}")
