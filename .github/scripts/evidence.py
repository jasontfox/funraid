"""Shared policy for recording and verifying hosted simulator evidence."""

import hashlib
import json
import math
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parents[2]
INVENTORY = "docs/designs/ci-baseline-cases.json"
SCHEME = "Funraid.xcodeproj/xcshareddata/xcschemes/Funraid.xcscheme"
POLICY_PATHS = (".github", "FunraidTests", "Funraid.xcodeproj", "scripts", INVENTORY)
PROJECT = b"Funraid.xcodeproj/project.pbxproj"
VERSION_SETTINGS = {
    b"MARKETING_VERSION": rb"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}",
    b"CURRENT_PROJECT_VERSION": rb"[1-9][0-9]*",
}
WORKFLOWS = {
    "26": ".github/workflows/internal-testflight.yml",
    "27": ".github/workflows/internal-testflight.yml",
}
JOB_KEYS = {"26": "test26", "27": "test"}
EVENTS = {
    "26": ("pull_request", "push", "workflow_dispatch"),
    "27": ("pull_request", "push", "workflow_dispatch"),
}
ENVIRONMENT_FIELDS = (
    "runner_image", "runner_image_version", "xcode", "xcode_build", "sdk",
    "simulator_sdk", "simulator_device", "simulator_runtime", "simulator_runtime_build",
)
ENVIRONMENTS = {
    "26": dict(zip(ENVIRONMENT_FIELDS, (
        "macos26", "20261215.0569.1", "26.6", "17F113", "26.5",
        "26.5", "iPhone-17e", "26.5", "23F77",
    ))),
    "27": dict(zip(ENVIRONMENT_FIELDS, (
        "macos27", "20261216.0451.1", "27.2", "27B52", "27.2",
        "27.2", "iPhone-17e", "27.2", "24B8117",
    ))),
}
SELECTORS = {
    "full": [],
    "targeted": ["FunraidTests/DockerClientTests", "FunraidTests/ActionButtonStyleTests"],
}
IMAGE_NAMES = ("ActionButtons-Standard.png", "ActionButtons-Accessibility.png")
CASE_ID = re.compile(r"FunraidTests\.[A-Za-z_]\w*/[A-Za-z_]\w*")
OBJECT_ID = re.compile(r"[0-9a-f]{40}")
SHA256 = re.compile(r"[0-9a-f]{64}")
IDENTITY_FIELDS = ("commit", "tree", "policy_sha256", "fixtures_sha256")
MANIFEST_FIELDS = (
    *IDENTITY_FIELDS, "schema", "lane", "repository", "workflow", "event",
    "run_id", "attempt", "job", "scheme", "configuration", "environment",
    "suites", "images",
)
SUITE_FIELDS = ("selectors", "expected", "cases", "result_sha256", "seconds")
CASE_FIELDS = ("id", "outcome", "seconds")


def _fields(value, expected, label):
    if type(value) is not dict or value.keys() != set(expected):
        raise ValueError(f"Invalid {label} fields")


def _matches(pattern, value):
    return type(value) is str and pattern.fullmatch(value) is not None


def _unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("Duplicate inventory key")
    return result


def inventory():
    """Read the approved test case arrays and check the shared scheme."""
    try:
        root = ET.parse(ROOT / SCHEME).getroot()
        cases = json.loads(
            (ROOT / INVENTORY).read_text(encoding="utf-8"),
            object_pairs_hook=_unique_object,
        )
    except (ET.ParseError, OSError, UnicodeError) as error:
        raise ValueError("Cannot read shared scheme or case inventory") from error

    targets = [
        testable
        for testable in root.findall("./TestAction/Testables/TestableReference")
        if any(
            reference.get("BlueprintName") == "FunraidTests"
            for reference in testable.findall("BuildableReference")
        )
    ]
    if root.tag != "Scheme" or len(targets) != 1 or targets[0].get("skipped") != "NO":
        raise ValueError("The shared scheme must enable exactly one FunraidTests testable")

    _fields(cases, SELECTORS, "inventory")
    for ids in cases.values():
        if (
            type(ids) is not list or not ids
            or any(not _matches(CASE_ID, item) for item in ids)
            or ids != sorted(set(ids))
        ):
            raise ValueError("Inventory IDs must be canonical, sorted and unique")
    targeted_classes = {selector.split("/")[1] for selector in SELECTORS["targeted"]}
    targeted = [
        case for case in cases["full"]
        if case.split("/")[0].split(".")[1] in targeted_classes
    ]
    if (
        cases["targeted"] != targeted
        or {case.split("/")[0].split(".")[1] for case in targeted} != targeted_classes
    ):
        raise ValueError("Targeted inventory must cover both selected classes")
    return cases


def _git(*args):
    try:
        return subprocess.run(
            ["git", "--no-replace-objects", *args],
            cwd=ROOT,
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
        ).stdout
    except (OSError, subprocess.CalledProcessError) as error:
        raise ValueError("Cannot read Git evidence identity") from error


def _object_id(output):
    try:
        value = output.decode("ascii").strip()
    except UnicodeError as error:
        raise ValueError("Invalid Git object ID") from error
    if not _matches(OBJECT_ID, value):
        raise ValueError("Invalid Git object ID")
    return value


def _tree_digest(commit, paths):
    return hashlib.sha256(_git("ls-tree", "-r", "-z", commit, "--", *paths)).hexdigest()


def _split_policy(records):
    projects = []
    other = []
    for record in records.split(b"\0"):
        metadata, _, path = record.partition(b"\t")
        if path == PROJECT:
            projects.append(metadata)
        else:
            other.append(record)
    if len(projects) == 1:
        project = re.fullmatch(rb"100644 blob ([0-9a-f]{40})", projects[0])
        if project:
            return other, project.group(1).decode("ascii")
    return other, None


def _normalized_project(blob):
    size = int(_git("cat-file", "-s", blob))
    if size > 1024 * 1024:
        return None
    contents = _git("cat-file", "blob", blob)
    for setting, number in VERSION_SETTINGS.items():
        assignment = re.compile(
            rb"^([ \t]*" + setting + rb"[ \t]*=[ \t]*)"
            rb"(" + number + rb")([ \t]*;[ \t]*\r?)$",
            re.MULTILINE,
        )
        matches = list(assignment.finditer(contents))
        if (
            len(matches) != 2 or matches[0][2] != matches[1][2]
            or len(re.findall(rb"\b" + setting + rb"\b", contents)) != 2
        ):
            return None
        contents = assignment.sub(rb"\g<1>__VERSION__\g<3>", contents)
    return contents


def same_policy(left, right):
    """Compare policy trees, allowing only the app version and build to differ."""
    if any(not _matches(OBJECT_ID, commit) for commit in (left, right)):
        raise ValueError("Expected full lowercase Git object IDs")
    left_records = _git("ls-tree", "-r", "-z", left, "--", *POLICY_PATHS)
    right_records = _git("ls-tree", "-r", "-z", right, "--", *POLICY_PATHS)
    if hashlib.sha256(left_records).digest() == hashlib.sha256(right_records).digest():
        return True
    left_other, left_blob = _split_policy(left_records)
    right_other, right_blob = _split_policy(right_records)
    if left_other != right_other or left_blob is None or right_blob is None:
        return False
    normalized = _normalized_project(left_blob)
    return normalized is not None and normalized == _normalized_project(right_blob)


def docs_only(base, commit):
    """Recognize a nonempty raw diff limited to regular prose Markdown files."""
    if any(not _matches(OBJECT_ID, value) for value in (base, commit)):
        raise ValueError("Expected full lowercase Git object IDs")
    diff = _git("diff-tree", "-r", "--raw", "--no-commit-id", "--no-abbrev", "-z",
                "--no-renames", "--no-ext-diff", "--no-textconv", "--ignore-submodules=none",
                base, commit, "--")
    records = diff.split(b"\0")
    if records[-1] != b"" or len(records) < 3 or len(records) % 2 == 0:
        return False
    for metadata, path in zip(records[0:-1:2], records[1:-1:2]):
        if path not in (b"README.md", b"CONTRIBUTING.md") and not re.fullmatch(
            rb"docs/designs/[a-z0-9][a-z0-9-]*[.]md", path
        ):
            return False
        record = re.fullmatch(rb":([0-7]{6}) ([0-7]{6}) ([0-9a-f]{40}) ([0-9a-f]{40}) ([ADM])",
                              metadata)
        if record is None:
            return False
        old_mode, new_mode, old_blob, new_blob, status = record.groups()
        modes = {b"A": (b"000000", b"100644"), b"D": (b"100644", b"000000"),
                 b"M": (b"100644", b"100644")}
        if (old_mode, new_mode) != modes[status]:
            return False
        empty_blob = b"0" * 40
        if (old_blob == empty_blob) != (status == b"A") or (
            (new_blob == empty_blob) != (status == b"D")
        ):
            return False
    return True


def identity(commit, *, reviewed_commit=None):
    """Compute the tested identity and require the trusted checkout's policy."""
    if not _matches(OBJECT_ID, commit):
        raise ValueError("Expected a full lowercase Git commit ID")
    if reviewed_commit is not None and reviewed_commit != commit:
        raise ValueError("Reviewed commit differs from the tested commit")
    if _git("cat-file", "-t", commit) != b"commit\n":
        raise ValueError("Expected a Git commit object")

    trusted = _object_id(_git("rev-parse", "HEAD"))
    tree = _object_id(_git("rev-parse", f"{commit}^{{tree}}"))
    policy = _tree_digest(commit, POLICY_PATHS)
    fixtures = _tree_digest(commit, ("FunraidTests",))
    if reviewed_commit is None and commit != trusted and (
        not same_policy(commit, trusted)
        or fixtures != _tree_digest(trusted, ("FunraidTests",))
    ):
        raise ValueError("Tested policy or fixtures differ from the trusted checkout")
    return dict(commit=commit, tree=tree, policy_sha256=policy, fixtures_sha256=fixtures)


def cases_digest(cases):
    """Hash canonical UTF-8 case results."""
    payload = json.dumps(cases, sort_keys=True, separators=(",", ":"), allow_nan=False)
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def _duration(value):
    try:
        valid = type(value) in (int, float) and value >= 0 and math.isfinite(value)
    except OverflowError:
        valid = False
    if not valid:
        raise ValueError("Invalid test duration")
    return value


def _validate_suite(suite, name, ids):
    _fields(suite, SUITE_FIELDS, "suite")
    if suite["selectors"] != SELECTORS[name] or suite["expected"] != ids:
        raise ValueError("Suite selectors or expected IDs differ from the inventory")
    cases = suite["cases"]
    if type(cases) is not list or len(cases) != len(ids):
        raise ValueError("Invalid case result count")
    for case, case_id in zip(cases, ids):
        _fields(case, CASE_FIELDS, "case")
        if case["id"] != case_id or case["outcome"] != "passed":
            raise ValueError("Case results must match the inventory and all pass")
        _duration(case["seconds"])
    try:
        total = math.fsum(case["seconds"] for case in cases)
    except OverflowError as error:
        raise ValueError("Invalid suite duration") from error
    if _duration(suite["seconds"]) != _duration(total):
        raise ValueError("Suite duration differs from the case total")
    if not _matches(SHA256, suite["result_sha256"]) or suite["result_sha256"] != cases_digest(cases):
        raise ValueError("Invalid case result digest")


def validate(manifest, lane, commit, *, reviewed_commit=None):
    """Require a complete manifest for the specified lane and tested commit."""
    if type(lane) is not str or lane not in WORKFLOWS:
        raise ValueError("Unknown simulator lane")
    _fields(manifest, MANIFEST_FIELDS, "manifest")
    fixed = {
        "lane": lane,
        "repository": "jasontfox/funraid",
        "workflow": WORKFLOWS[lane],
        "job": JOB_KEYS[lane],
        "scheme": "Funraid",
        "configuration": "Debug",
    }
    if (
        type(manifest["schema"]) is not int or manifest["schema"] != 1
        or any(manifest[key] != value for key, value in fixed.items())
        or manifest["event"] not in EVENTS[lane]
    ):
        raise ValueError("Invalid manifest metadata")
    for field in ("run_id", "attempt"):
        if type(manifest[field]) is not int or manifest[field] < 1:
            raise ValueError("Invalid run or attempt")
    for field, value in identity(commit, reviewed_commit=reviewed_commit).items():
        if manifest[field] != value:
            raise ValueError("Manifest Git identity differs from the tested commit")

    environment = manifest["environment"]
    _fields(environment, ENVIRONMENT_FIELDS, "environment")
    if environment != ENVIRONMENTS[lane]:
        raise ValueError("Unrecognized hosted simulator environment")

    suites = manifest["suites"]
    _fields(suites, ("full", "targeted") if lane == "26" else ("full",), "suites")
    approved_cases = inventory()
    for name, suite in suites.items():
        _validate_suite(suite, name, approved_cases[name])

    images = manifest["images"]
    _fields(images, IMAGE_NAMES if lane == "26" else (), "images")
    if any(not _matches(SHA256, digest) for digest in images.values()):
        raise ValueError("Invalid image digest")
