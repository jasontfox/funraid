"""Record one hosted simulator attempt from its private Xcode test results."""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import uuid

from evidence import (
    IMAGE_NAMES, INTEGRATED26_JOB, SELECTORS, cases_digest, identity, inventory, validate,
)


ROOT = Path(__file__).resolve().parents[2]

def read(*command):
    return subprocess.check_output(command, cwd=ROOT, text=True, stderr=subprocess.DEVNULL)


def environment(lane, simulator):
    simctl = json.loads(read("xcrun", "simctl", "list", "--json"))
    runtime_id, device = next(
        (runtime_id, device)
        for runtime_id, devices in simctl["devices"].items()
        for device in devices
        if device["udid"].lower() == simulator
    )
    runtime = next(item for item in simctl["runtimes"] if item["identifier"] == runtime_id)
    if not device["isAvailable"] or not runtime["isAvailable"]:
        raise ValueError("Selected simulator is unavailable")
    if not runtime["identifier"].startswith(f"com.apple.CoreSimulator.SimRuntime.iOS-{lane}-"):
        raise ValueError("Selected simulator does not match the lane")

    xcode, build = read("xcodebuild", "-version").splitlines()
    return {
        "runner_image": os.environ.get("ImageOS", "local"),
        "runner_image_version": os.environ.get("ImageVersion", "local"),
        "xcode": xcode.removeprefix("Xcode "),
        "xcode_build": build.removeprefix("Build version "),
        "sdk": read("xcrun", "--sdk", "iphoneos", "--show-sdk-version").strip(),
        "simulator_sdk": read("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version").strip(),
        "simulator_device": device["deviceTypeIdentifier"].removeprefix(
            "com.apple.CoreSimulator.SimDeviceType."
        ),
        "simulator_runtime": runtime["version"],
        "simulator_runtime_build": runtime["buildversion"],
    }


def cases(nodes):
    for node in nodes:
        children = node.get("children", [])
        if node["nodeType"] != "Test Case":
            yield from cases(children)
            continue
        if children:
            raise ValueError("Unexpected children of a test case")
        identifier = node["nodeIdentifier"].removesuffix("()")
        identifier = re.sub(r"^FunraidTests/", "FunraidTests.", identifier)
        match = re.fullmatch(
            r"(?:FunraidTests\.)?([A-Za-z_][A-Za-z_0-9]*/[A-Za-z_][A-Za-z_0-9]*)",
            identifier,
        )
        if match is None:
            raise ValueError("Unexpected test identifier")
        seconds = node["durationInSeconds"]
        if type(seconds) not in (int, float) or not math.isfinite(seconds) or seconds < 0:
            raise ValueError("Invalid test duration")
        if node["result"].lower() != "passed":
            raise ValueError("Test case did not pass")
        yield {"id": f"FunraidTests.{match[1]}", "outcome": "passed", "seconds": seconds}


def suite(name, expected, bundle):
    result = json.loads(read("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle))
    records = sorted(cases(result["testNodes"]), key=lambda case: case["id"])
    return {
        "selectors": SELECTORS[name],
        "expected": expected,
        "cases": records,
        "result_sha256": cases_digest(records),
        "seconds": math.fsum(case["seconds"] for case in records),
    }


def screenshots(directory):
    images = {}
    for name in IMAGE_NAMES:
        data = (directory / name).read_bytes()
        if not data.startswith(b"\x89PNG\r\n\x1a\n"):
            raise ValueError("Unexpected screenshot format")
        images[name] = hashlib.sha256(data).hexdigest()
    return images


def record(lane, simulator, temp):
    commit = read("git", "rev-parse", "HEAD").strip()
    tree = read("git", "rev-parse", "HEAD^{tree}").strip()
    if commit != os.environ["GITHUB_SHA"]:
        raise ValueError("Checkout does not match the event commit")
    if [commit, tree] != (temp / "evidence-checkout").read_text().splitlines():
        raise ValueError("Checkout changed during tests")
    repository = os.environ["GITHUB_REPOSITORY"]
    workflow, separator, ref = os.environ["GITHUB_WORKFLOW_REF"].partition("@")
    if not workflow.startswith(f"{repository}/") or not separator or not ref:
        raise ValueError("Unexpected workflow ref")
    manifest = {
        **identity(commit),
        "schema": 1,
        "lane": lane,
        "repository": repository,
        "workflow": workflow[len(repository) + 1:],
        "event": os.environ["GITHUB_EVENT_NAME"],
        "run_id": int(os.environ["GITHUB_RUN_ID"]),
        "attempt": int(os.environ["GITHUB_RUN_ATTEMPT"]),
        "job": os.environ["GITHUB_JOB"],
        "scheme": "Funraid",
        "configuration": "Debug",
        "environment": environment(lane, simulator),
        "suites": {},
        "images": {},
    }
    expected = inventory()
    manifest["suites"]["full"] = suite("full", expected["full"], temp / "Full.xcresult")
    if lane == "26":
        manifest["suites"]["targeted"] = suite(
            "targeted", expected["targeted"], temp / "ActionButtons.xcresult"
        )
        manifest["images"] = screenshots(temp / "action-button-screenshots")
    validate(manifest, lane, commit, integrated26=manifest["job"] == INTEGRATED26_JOB)
    (temp / "evidence.json").write_text(
        json.dumps(manifest, indent=2, allow_nan=False) + "\n", encoding="utf-8"
    )
    counts = ", ".join(f"{name} {len(result['cases'])}" for name, result in manifest["suites"].items())
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a", encoding="utf-8") as summary:
        print(
            f"iOS {lane} | {counts} | run {manifest['run_id']} | attempt {manifest['attempt']} "
            f"| tree `{tree}`",
            file=summary,
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lane", choices=("26", "27"))
    parser.add_argument("simulator", type=uuid.UUID)
    args = parser.parse_args()
    try:
        record(args.lane, str(args.simulator), Path(os.environ["RUNNER_TEMP"]))
    except (OSError, subprocess.CalledProcessError, ValueError, StopIteration, KeyError, TypeError,
            AttributeError, OverflowError, RecursionError):
        print("Simulator evidence recording failed", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
