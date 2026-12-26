"""Read back the accepted internal TestFlight pilot."""

import hashlib
import json
from pathlib import Path
import sys

from testflight_notes import Apple, Budget, VerificationError, verify


VERSION = "0.25.1"
BUILD_NUMBER = "1079"
BUILD_ID = "c6e861e2-0579-4732-b313-ebc46d16b735"
NOTES_DIGEST = "7a974518787bedd5877d1db016cd8e47883f792af2997ff70118770082da2708"


def read_notes():
    path = Path("release-notes") / f"{VERSION}.md"
    try:
        raw = path.read_bytes()
    except OSError:
        raise VerificationError("The tagged release notes could not be read.") from None
    if hashlib.sha256(raw).hexdigest() != NOTES_DIGEST:
        raise VerificationError("The tagged release notes digest did not match.")
    return raw.decode("utf-8").removesuffix("\n")


def main():
    report = {
        "version": VERSION,
        "build_number": BUILD_NUMBER,
        "processing": "unconfirmed",
        "notes": "unconfirmed",
        "group_availability": "unconfirmed",
        "tester_receipt": "unconfirmed",
    }
    status = 0
    try:
        notes = read_notes()
        budget = Budget()
        verify(Apple(budget, read_only=True), budget, VERSION, BUILD_NUMBER,
               notes, report, expected_build_id=BUILD_ID)
        if (
            report.get("build_id") != BUILD_ID
            or report["processing"] != "valid"
            or report["notes"] != "verified"
            or report["group_availability"] != "verified"
        ):
            raise VerificationError("The accepted TestFlight pilot was not verified.")
    except VerificationError as exc:
        print(str(exc), file=sys.stderr)
        status = 1
    print(json.dumps(report))
    return status


if __name__ == "__main__":
    sys.exit(main())
