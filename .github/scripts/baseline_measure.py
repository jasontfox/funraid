"""Collect sanitized cold and warm simulator measurements for the CI baseline."""

import argparse
from collections import Counter
import hashlib
import json
import math
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile
import time
import uuid

from baseline_check import check


ROOT = Path(__file__).resolve().parents[2]
SCHEME = ROOT / "Funraid.xcodeproj/xcshareddata/xcschemes/Funraid.xcscheme"
INVENTORY = ROOT / "docs/designs/ci-baseline-cases.json"
TARGETED = (
    "-only-testing:FunraidTests/DockerClientTests",
    "-only-testing:FunraidTests/ActionButtonStyleTests",
)
SCREENSHOTS = ("ActionButtons-Standard.png", "ActionButtons-Accessibility.png")
COMMAND_ERRORS = (OSError, subprocess.CalledProcessError, ValueError, KeyError, TypeError)
SETUP_ERRORS = COMMAND_ERRORS + (StopIteration,)


def read(*command):
    return subprocess.check_output(command, cwd=ROOT, text=True, stderr=subprocess.DEVNULL)


def read_json(*command):
    return json.loads(read(*command))


def token(value):
    if re.fullmatch(r"[a-zA-Z0-9._-]+", value) is None:
        raise ValueError("Unexpected metadata format")
    return value


def provenance(lane, simulator):
    simctl = read_json("xcrun", "simctl", "list", "--json")
    runtime_id, device = next(
        (runtime_id, device)
        for runtime_id, devices in simctl["devices"].items()
        for device in devices
        if device["udid"].lower() == simulator.lower()
    )
    runtime = next(item for item in simctl["runtimes"] if item["identifier"] == runtime_id)
    model = token(device["deviceTypeIdentifier"].removeprefix("com.apple.CoreSimulator.SimDeviceType."))
    version = token(runtime["version"])
    if (
        not device["isAvailable"]
        or device["state"] != "Shutdown"
        or not runtime["isAvailable"]
        or not version.startswith(f"{lane}.")
        or not model.startswith("iPhone-")
        or lane == "27" and (version != "27.2" or model != "iPhone-17e")
    ):
        raise ValueError("Selected simulator does not match the requested lane")
    xcode, build = read("xcodebuild", "-version").splitlines()
    return {
        "git_sha": token(read("git", "rev-parse", "HEAD").strip()),
        "git_tree": token(read("git", "rev-parse", "HEAD^{tree}").strip()),
        "runner_image": token(os.environ.get("ImageOS", "local")),
        "runner_image_version": token(os.environ.get("ImageVersion", "local")),
        "xcode": token(xcode.removeprefix("Xcode ")),
        "xcode_build": token(build.removeprefix("Build version ")),
        "sdk": token(read("xcrun", "--sdk", "iphoneos", "--show-sdk-version").strip()),
        "simulator_sdk": token(read("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version").strip()),
        "simulator_device": model,
        "simulator_runtime": version,
        "simulator_runtime_build": token(runtime["buildversion"]),
    }


def cases(nodes):
    for node in nodes:
        if node["nodeType"] == "Test Case":
            identifier = node["nodeIdentifier"].removesuffix("()")
            identifier = re.sub(r"^FunraidTests/", "FunraidTests.", identifier)
            match = re.fullmatch(r"(?:FunraidTests\.)?([A-Za-z_][A-Za-z_0-9]*/[A-Za-z_][A-Za-z_0-9]*)", identifier)
            if match is None:
                raise ValueError("Unexpected test identifier format")
            duration = node["durationInSeconds"]
            if type(duration) not in (int, float) or not math.isfinite(duration) or duration < 0:
                raise ValueError("Invalid test duration")
            result = node["result"].lower()
            if result not in {"passed", "failed", "skipped", "expected failure", "unknown"}:
                raise ValueError("Unexpected test outcome")
            yield {"id": f"FunraidTests.{match[1]}", "outcome": result, "seconds": duration}
        else:
            yield from cases(node.get("children", []))


def count(value, minimum=0):
    if type(value) is not int or value < minimum:
        raise ValueError("Invalid coverage count")
    return value


def coverage(bundle, tracked):
    report = read_json("xcrun", "xccov", "view", "--report", "--json", bundle)
    functions = Counter()
    archive_paths = {}
    for target in report["targets"]:
        if target["name"] != "Funraid.app":
            continue
        for file in target["files"]:
            raw_path = file["path"]
            path = Path(raw_path).resolve()
            if path not in tracked:
                continue
            relative = tracked[path]
            archive_paths[raw_path] = relative
            for function in file["functions"]:
                name = function["name"]
                if not isinstance(name, str) or not name or any(c in name for c in "/\\\r\n"):
                    raise ValueError("Unexpected coverage function name")
                key = (relative, name, count(function["lineNumber"], 1))
                functions[key] += count(function["executionCount"])

    lines = Counter()
    for raw_path, relative in archive_paths.items():
        archive = read_json("xcrun", "xccov", "view", "--archive", "--file", raw_path, "--json", bundle)
        rows = archive[raw_path]
        if not rows:
            raise ValueError("Empty coverage file")
        for row in rows:
            executable = row["isExecutable"]
            if type(executable) is not bool:
                raise ValueError("Invalid coverage line status")
            if executable:
                key = (relative, count(row["line"], 1))
                lines[key] += count(row["executionCount"])
    if not lines or not functions:
        raise ValueError("Empty app coverage")
    return {
        "lines": [
            {"path": path, "line": line, "hits": hits}
            for (path, line), hits in sorted(lines.items())
        ],
        "functions": [
            {"path": path, "name": name, "line": line, "hits": hits}
            for (path, name, line), hits in sorted(functions.items())
        ],
    }


def screenshots(bundle, private, output, phase):
    read("xcrun", "xcresulttool", "export", "attachments", "--path", bundle, "--output-path", private)
    manifest = json.loads((private / "manifest.json").read_text())
    attachments = [item for test in manifest for item in test["attachments"]]
    images = []
    for name in SCREENSHOTS:
        stem = re.escape(Path(name).stem)
        suffix = r"(?:_[0-9]+_[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12})?"
        suggested = re.compile(stem + suffix + r"\.png")
        matching = [
            item["exportedFileName"]
            for item in attachments
            if suggested.fullmatch(item["suggestedHumanReadableName"])
        ]
        if len(matching) != 1:
            raise ValueError("Missing or duplicate screenshot")
        filename = matching[0]
        if Path(filename).name != filename or Path(filename).suffix.lower() != ".png":
            raise ValueError("Unexpected screenshot filename")
        data = (private / filename).read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            raise ValueError("Unexpected screenshot format")
        images.append((f"{phase}-{name}", data))
    for filename, data in images:
        (output / filename).write_bytes(data)
    return [
        {"filename": filename, "sha256": hashlib.sha256(data).hexdigest()}
        for filename, data in images
    ]


def measure(phase, suite, simulator, output, private, metadata, expected, tracked):
    label = f"{phase}-{suite}"
    bundle = private / f"{label}.xcresult"
    record = {
        **metadata,
        "phase": phase,
        "suite": suite,
        "outcome": "failed",
        "cases": [],
        "images": [],
    }
    started = time.monotonic()
    stage = "xcodebuild"
    try:
        options = TARGETED if suite == "targeted" else ()
        with (private / f"{label}.log").open("w") as log:
            process = subprocess.run(
                [
                    "xcodebuild", "test", "-project", "Funraid.xcodeproj", "-scheme", "Funraid",
                    "-destination", f"platform=iOS Simulator,id={simulator}",
                    "-derivedDataPath", private / "DerivedData", "-enableCodeCoverage", "YES",
                    "-resultBundlePath", bundle, *options, "CODE_SIGNING_ALLOWED=NO",
                ],
                cwd=ROOT,
                stdout=log,
                stderr=subprocess.STDOUT,
            )
        record["elapsed_seconds"] = time.monotonic() - started
        if process.returncode in {-signal.SIGINT, -signal.SIGTERM, 130, 143}:
            raise KeyboardInterrupt
        record["xcodebuild_exit_code"] = process.returncode
        outcome = "success" if process.returncode == 0 else "failed"

        stage = "cases" if outcome == "success" else "xcodebuild"
        result = read_json("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle)
        record["cases"] = sorted(cases(result["testNodes"]), key=lambda row: row["id"])
        check(SCHEME, expected, record["cases"], outcome)
        stage = "coverage"
        record["coverage"] = coverage(bundle, tracked)
        if suite == "targeted":
            stage = "screenshots"
            record["images"] = screenshots(bundle, private / f"{label}-attachments", output, phase)
        record["outcome"] = "success"
    except KeyboardInterrupt:
        record["outcome"] = "cancelled"
        record["failed_stage"] = stage
        raise
    except COMMAND_ERRORS:
        record["failed_stage"] = stage
        print(f"{label} failed during {stage}", file=sys.stderr)
    finally:
        record.setdefault("elapsed_seconds", time.monotonic() - started)
        (output / f"{label}.json").write_text(json.dumps(record, allow_nan=False, indent=2) + "\n")
    return record["outcome"] == "success"


def interrupt(_signum, _frame):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lane", choices=("26", "27"))
    parser.add_argument("simulator", type=uuid.UUID)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    output = args.output.resolve()
    if not output.is_dir() or any(output.iterdir()):
        parser.error("Output must be an existing empty directory")
    simulator = str(args.simulator).upper()
    signal.signal(signal.SIGTERM, interrupt)

    try:
        metadata = {"lane": args.lane, **provenance(args.lane, simulator)}
        inventory = json.loads(INVENTORY.read_text())
        tracked = {
            (ROOT / path).resolve(): path
            for path in read("git", "ls-files", "-z", "--", "Funraid/").split("\0")
            if path.endswith(".swift")
        }
        suites = ("targeted", "full") if args.lane == "26" else ("full",)
        with tempfile.TemporaryDirectory(prefix="funraid-ci-baseline-") as directory:
            private = Path(directory)
            read("xcrun", "simctl", "erase", simulator)
            results = [
                measure(phase, suite, simulator, output, private, metadata, inventory[suite], tracked)
                for phase in ("cold", "warm")
                for suite in suites
            ]
        return 0 if all(results) else 1
    except KeyboardInterrupt:
        print("CI baseline measurement cancelled", file=sys.stderr)
        return 130
    except SETUP_ERRORS:
        print("CI baseline measurement setup failed", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
