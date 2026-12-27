# Offline recovery proof replay

Run from the root of a disposable Git checkout. The fixture experiment uses the checked-in gate, archive verifier and publisher with synthetic GitHub transport. The historical IDs describe #137 and the harness preserves them to make provenance visible. In the reopen projections, the second lane uses a recorded job ID under a synthetic new run ID. The assertions check canonical links for each simulated origin. Printed historical input links map those IDs back to the jobs on #137.

    python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py'
    sed -n '/^```python$/,/^```$/p' docs/designs/runner-replay.md | sed '1d;$d' | PYTHONPATH=.github/scripts python3 -B -

```python
from copy import deepcopy
import unittest
from unittest.mock import patch

import ci_gate as gate
import evidence
import test_evidence_shadow_proof as proof_tests
import test_evidence_verifier as verifier_tests
from test_evidence_gate import GateTests
from test_evidence_publisher import PublisherTests

RUN = 52125920441
NEW = RUN + 1  # Synthetic run ID, not a historical lookup.
LANES = ("26", "27")
# Historical lane records in order 26, 27.
ATTEMPTS = (
    (161181842287, 161181842357),
    (161188608366, 161188608365),
    (161195233336, 161195233351),
)
MISSING = (161181842287, 161188608365)
RETAINED = (161181842357, 161188608366)
UNAVAILABLE = {RETAINED[0]: (17983735929,), RETAINED[1]: (17983423605, 17982989141)}
ANNOTATION = "The job was not acquired by Runner of type hosted even after multiple attempts"


def controls():
    cases = {
        GateTests: ("test_reject_incomplete_or_carried_jobs",
                    "test_protected_observer_for_completed_mixed_run",
                    "test_policy_drift_requires_single_ack_and_all_fresh",
                    "test_reject_failed_selector_or_simulator"),
        proof_tests.ProofTests: (
            "test_historical_pr_uses_checkout_and_returns_exact_verified_results",
            "test_expired_oversized_and_malformed_archives_never_produce_a_proof",
        ),
        PublisherTests: ("test_publish_success", "test_superseded_attempt_is_ignored",
                         "test_reused_source_supersession_blocks_success",
                         "test_supersession_during_verification_blocks_publication",
                         "test_unsuccessful_current_run_publishes_failure"),
    }
    suite = unittest.TestSuite(cls(name) for cls, names in cases.items() for name in names)
    assert unittest.TextTestRunner().run(suite).wasSuccessful()


def archive(run, attempt, lane, job, mutation=None):
    case = proof_tests.ProofTests()
    case.setUp()
    try:
        with patch.object(proof_tests, "RUN", run), patch.object(verifier_tests, "RUN", run):
            fixture = case.prepare(lane=lane, attempt=attempt)
            fixture.job["id"] = case.job_id = job
            if mutation == "ambiguous-archive":
                fixture.artifacts["duplicate"] = dict(fixture.artifacts["evidence"], id=346)
            if mutation == "absent-screenshots":
                del fixture.artifacts["images"]
            if mutation == "stale-archive":
                fixture.artifacts["evidence"]["created_at"] = verifier_tests.time_at(-3600)
            if mutation == "expired":
                fixture.artifacts["evidence"]["expired"] = True
            if mutation == "tampered":
                fixture.archives["evidence"] = b"tampered"
            if mutation == "toolchain":
                fixture.manifest["environment"]["xcode_build"] = "wrong"
                fixture.set_manifest()
            if mutation == "missing":
                fixture.artifacts.clear()
            if mutation == "test-failure":
                fixture.job["conclusion"] = "failure"
            try:
                result = case.collect(commit=fixture.commit, base=proof_tests.BASE, head=proof_tests.HEAD)
            except ValueError as error:
                assert str(error) == "Simulator proof unavailable"
                return None
    finally:
        case.doCleanups()
    if result is None:
        return None
    assert result["job_id"] == job
    suites = ("full", "targeted") if lane == "26" else ("full",)
    assert set(result["cases"]) == set(suites)
    for name in suites:
        assert result["cases"][name] == [[test, "passed"] for test in evidence.inventory()[name]]
    assert set(result["images"]) == (set(evidence.IMAGE_NAMES) if lane == "26" else set())
    return result


def url_for(run, identifier):
    return f"https://github.com/jasontfox/funraid/actions/runs/{run}/job/{identifier}"


def job(run, attempt, lane, identifier, outcome):
    acquired = outcome in {"success", "failure", "cancelled-after-start"}
    conclusion = "cancelled" if outcome in {"miss", "cancelled-after-start"} else outcome
    url = url_for(run, identifier)
    return dict(run=run, attempt=attempt, lane=lane, id=identifier, conclusion=conclusion,
                runner_id=1000000001 if acquired else 0, steps=["test"] if acquired else [],
                check={"app": "github-actions", "details_url": url,
                       "annotations": [{"annotation_level": "failure", "message": ANNOTATION}]
                       if outcome == "miss" else []}, url=url)


def example(missing):
    other = 1 - missing
    source_ids = ATTEMPTS[missing]
    current_ids = ((ATTEMPTS[1][0], ATTEMPTS[2][1]) if missing == 0 else
                   (ATTEMPTS[2][0], ATTEMPTS[0][1]))
    # Reverse uses the opposite observed lane jobs as input; its event sequence is synthetic.
    common = dict(attempt=1, latest_attempt=1, pr=137, repository=1485204703,
                  workflow="internal-testflight.yml", actor=4161622, event="pull_request",
                  parents=("base", "head"), tree="tree", policy="policy",
                  selector="success", delivery="skipped")
    source = dict(common, id=RUN, merge="merge-before", minutes=1, conclusion="failure",
                  gate="nonassignment", fresh=LANES,
                  jobs={lane: job(RUN, 1, lane, source_ids[index],
                                  "miss" if index == missing else "success")
                        for index, lane in enumerate(LANES)})
    current = dict(common, id=NEW, merge="merge-after", minutes=2, conclusion="success",
                   reopen_pr=137, reopen_owner=4161622, reopen_count=1,
                   related=[RUN, NEW], head_status="failure", fresh=(LANES[missing],),
                   jobs={lane: job(NEW, 1, lane, current_ids[index],
                                   "success" if index == missing else "skipped")
                         for index, lane in enumerate(LANES)})
    return source, current, LANES[missing], LANES[other]


def recover(source, current, phase, artifact_mutation=None):
    # The completed failed source is checked here before the successful-job archive
    # control below. The production verifier does not accept this failed run envelope.
    def reject(reason):
        return ("fresh" if phase == "selection" else "blocking", (), reason)

    if current["related"] != [source["id"], current["id"]] or current["reopen_count"] != 1:
        return reject("related_history")
    if (source["minutes"] >= current["minutes"] or source["id"] == current["id"]
            or current["head_status"] != "failure"):
        return reject("publication_order")
    for field, value in {
        "repository": 1485204703, "workflow": "internal-testflight.yml",
        "actor": 4161622, "event": "pull_request", "attempt": 1, "latest_attempt": 1,
        "selector": "success", "delivery": "skipped",
    }.items():
        if source[field] != value or current[field] != value:
            return reject(field)
    if current["reopen_pr"] != source["pr"] or current["reopen_owner"] != 4161622:
        return reject("reopen_identity")
    for field in ("pr", "parents", "tree", "policy"):
        if source[field] != current[field]:
            return reject(field)
    if not source["merge"] or not current["merge"]:
        return reject("merge_unavailable")
    if (source["conclusion"], source["gate"], source["fresh"]) != ("failure", "nonassignment", LANES):
        return reject("source_state")
    seen = set()
    for run in (source, current):
        if set(run["jobs"]) != set(LANES):
            return reject("missing_job")
        for lane, item in run["jobs"].items():
            if type(item["id"]) is not int or item["id"] <= 0 or item["id"] in seen:
                return reject("job_id")
            seen.add(item["id"])
            if item["url"] != url_for(run["id"], item["id"]):
                return reject("job_url")
            if (item["run"], item["attempt"], item["lane"]) != (run["id"], 1, lane):
                return reject("lane_identity")
    missed = [lane for lane, item in source["jobs"].items() if item["conclusion"] == "cancelled"]
    if len(missed) != 1:
        return reject("missing_lane_count")
    missing, = missed
    retained, = set(LANES) - {missing}
    absent = source["jobs"][missing]
    check_run = absent["check"]
    annotations = check_run.get("annotations")
    complete = isinstance(annotations, list) and all(
        isinstance(item, dict) and item.get("annotation_level") in {"failure", "notice"}
        and isinstance(item.get("message"), str) and item["message"].strip()
        for item in annotations
    )
    failures = [item["message"] for item in annotations if item["annotation_level"] == "failure"] if complete else []
    if (absent["runner_id"] != 0 or absent["steps"] or check_run.get("app") != "github-actions"
            or check_run.get("details_url") != absent["url"] or failures != [ANNOTATION]):
        return reject("nonassignment_identity")
    original = source["jobs"][retained]
    if original["conclusion"] != "success" or not original["runner_id"] or not original["steps"]:
        return reject("retained_job_failed")
    if not archive(source["id"], 1, retained, original["id"], artifact_mutation):
        return reject("source_archive")
    if phase == "selection":
        return ("one-lane", (original["id"],), f"fresh-{missing}")
    skip, fresh = current["jobs"][retained], current["jobs"][missing]
    if current["fresh"] != (missing,) or (skip["conclusion"], skip["runner_id"], skip["steps"]) != ("skipped", 0, []):
        return reject("current_skip")
    if (fresh["conclusion"] != "success" or current["conclusion"] != "success"
            or not fresh["runner_id"] or not fresh["steps"]):
        return reject("current_job_failed")
    if not archive(current["id"], 1, missing, fresh["id"]):
        return reject("current_archive")
    origins = {missing: fresh, retained: original}
    return ("passing", tuple(origins[lane]["id"] for lane in LANES),
            tuple((origins[lane]["run"], origins[lane]["attempt"], origins[lane]["id"],
                   origins[lane]["url"]) for lane in LANES))


def check(variant, scenario, actual, verdict, ids=(), reason=None):
    assert actual[:2] == (verdict, ids), (variant, scenario, actual)
    if reason is not None:
        assert actual[2] == reason, (variant, scenario, actual)
    detail = actual[2]
    if isinstance(detail, tuple):
        triples = " ".join(f"{run}.{attempt}.{job_id}" for run, attempt, job_id, _ in detail)
        history = " ".join(url_for(RUN, identifier) for identifier in ids)
        detail = f"modeled origins {triples} historical inputs {history}"
    print(f"{variant:10} {scenario:24} expected={verdict} actual={actual[0]} ids={actual[1]} {detail}")


def full(ids, attempt, outcomes):
    if outcomes != ("success", "success"):
        for lane, identifier, outcome in zip(LANES, ids, outcomes):
            if outcome == "success":
                assert archive(RUN, attempt, lane, identifier) is not None
            if outcome == "failure":
                assert archive(RUN, attempt, lane, identifier, "test-failure") is None
        return ("blocking", (), "/".join(outcomes))
    results = [archive(RUN, attempt, lane, identifier) for lane, identifier in zip(LANES, ids)]
    assert all(results)
    return ("passing", tuple(result["job_id"] for result in results), "fresh-both")


def gate_subset():
    case = GateTests()
    case.setUp()
    try:
        case.records[1]["run_attempt"] = 1
        try:
            gate.jobs(case.run, completed=True)
        except ValueError as error:
            return ("blocking", (), str(error))
        raise AssertionError("carried job accepted")
    finally:
        case.doCleanups()


def retry(plan):
    verdict = ("blocking", (), "no attempts")
    for attempt, (ids, outcomes) in enumerate(plan, start=1):
        verdict = full(ids, attempt, outcomes)
        if verdict[0] == "passing":
            break
    return verdict


controls()
both = ("success", "success")
miss_26 = (ATTEMPTS[0], ("miss", "success"))
miss_27 = (ATTEMPTS[1], ("success", "miss"))
fresh = (ATTEMPTS[2], both)
for scenario, plan in (
    ("healthy", (fresh,)), ("one-miss", (miss_26, fresh)),
    ("alternating", (miss_26, miss_27, fresh)), ("reverse", (miss_27, miss_26, fresh)),
    ("both-miss", ((MISSING, ("miss", "miss")), fresh)),
):
    check("full", scenario, retry(plan), "passing", ATTEMPTS[2])
check("full", "repeat", retry((miss_26,) * 3), "blocking")
check("full", "test-failure", full(ATTEMPTS[0], 1, ("failure", "success")), "blocking")
for order, scenario in enumerate(("alternating", "reverse")):
    source, current, missing, retained = example(order)
    check("subset", scenario, gate_subset(), "blocking", reason="job_identity")
    old = source["jobs"][retained]["id"]
    assert UNAVAILABLE[old]
    actual = archive(RUN, 1, retained, old, "missing")
    check("same-run", scenario, ("blocking" if actual is None else "passing", (),
                                 f"missing archives {UNAVAILABLE[old]}"), "blocking")
    check("reopen", scenario + "-selection", recover(source, current, "selection"),
          "one-lane", (old,), "fresh-" + missing)
    ids = tuple((current if lane == missing else source)["jobs"][lane]["id"] for lane in LANES)
    check("reopen", scenario, recover(source, current, "publication"), "passing", ids,
          tuple((run, 1, identifier, url_for(run, identifier)) for run, identifier in
                zip((NEW if lane == missing else RUN for lane in LANES), ids)))
for scenario in ("one-miss", "repeat"):
    check("subset", scenario, gate_subset(), "blocking", reason="job_identity")
    actual = archive(RUN, 1, "27", RETAINED[0], "missing")
    check("same-run", scenario, ("blocking" if actual is None else "passing", (),
                                 f"missing archives {UNAVAILABLE[RETAINED[0]]}"), "blocking")
check("reopen", "healthy", full(ATTEMPTS[2], 1, both), "passing", ATTEMPTS[2])
source, current, missing, retained = example(0)
ids = (ATTEMPTS[1][0], ATTEMPTS[0][1])
check("reopen", "one-miss", recover(source, current, "publication"), "passing", ids)
both_missing = deepcopy(source)
both_missing["jobs"][retained] = job(RUN, 1, retained, ids[1], "miss")
check("reopen", "both-miss-selection", recover(both_missing, current, "selection"), "fresh",
      reason="missing_lane_count")
check("reopen", "both-miss", full(ATTEMPTS[2], 2, both), "passing", ATTEMPTS[2])
repeat = deepcopy(current)
repeat["jobs"][missing]["conclusion"] = "cancelled"
check("reopen", "repeat", recover(source, repeat, "publication"), "blocking", reason="current_job_failed")
failed = deepcopy(current)
failed["jobs"][missing]["conclusion"] = "failure"
assert archive(NEW, 1, missing, ids[0], "test-failure") is None
check("reopen", "test-failure", recover(source, failed, "publication"), "blocking",
      reason="current_job_failed")
for field, value, reason in (
    ("repository", 0, "repository"), ("workflow", "other", "workflow"),
    ("parents", ("head", "base"), "parents"), ("tree", "other", "tree"),
    ("policy", "other", "policy"), ("latest_attempt", 2, "latest_attempt"),
    ("reopen_pr", 138, "reopen_identity"), ("reopen_owner", 0, "reopen_identity"),
    ("actor", 0, "actor"), ("reopen_count", 2, "related_history"),
    ("merge", None, "merge_unavailable"), ("related", [RUN, NEW, NEW + 1], "related_history"),
    ("head_status", "success", "publication_order"), ("minutes", 0, "publication_order"),
):
    mutated = dict(current, **{field: value})
    check("reopen", field, recover(source, mutated, "publication"), "blocking", reason=reason)
    check("reopen", field + "-selection", recover(source, mutated, "selection"), "fresh", reason=reason)
for field, value, reason in (
    ("runner_id", 999, "nonassignment_identity"), ("steps", ["checkout"], "nonassignment_identity"),
    ("check", {}, "nonassignment_identity"), ("lane", retained, "lane_identity"),
):
    mutated = deepcopy(source)
    mutated["jobs"][missing][field] = value
    check("reopen", field, recover(mutated, current, "publication"), "blocking", reason=reason)
check("reopen", "source-superseded", recover(dict(source, latest_attempt=2), current, "publication"),
      "blocking", reason="latest_attempt")
for mutation in ("missing", "expired", "tampered", "toolchain", "ambiguous-archive", "stale-archive"):
    check("reopen", mutation, recover(source, current, "publication", mutation),
          "blocking", reason="source_archive")
    check("reopen", mutation + "-selection", recover(source, current, "selection", mutation),
          "fresh", reason="source_archive")
annotated = deepcopy(source)
annotations = annotated["jobs"][missing]["check"]["annotations"]
annotations.append({"annotation_level": "notice", "message": "Due to capacity constraints, jobs targeting macOS arm64 runners may experience longer queue times."})
assert recover(annotated, current, "selection") == recover(source, current, "selection")
assert recover(annotated, current, "publication") == recover(source, current, "publication")
annotations.append({"annotation_level": "failure", "message": "An additional failure occurred"})
assert recover(annotated, current, "selection") == ("fresh", (), "nonassignment_identity")
assert recover(annotated, current, "publication") == ("blocking", (), "nonassignment_identity")
for field, value in (("runner_id", 0), ("steps", [])):
    mutated = deepcopy(current)
    mutated["jobs"][missing][field] = value
    check("reopen", "fresh-" + field, recover(source, mutated, "publication"),
          "blocking", reason="current_job_failed")
mutated = deepcopy(source)
mutated["jobs"][missing]["url"] = mutated["jobs"][missing]["check"]["details_url"] = "bogus"
check("reopen", "forged-job-url", recover(mutated, current, "publication"),
      "blocking", reason="job_url")
mutated = deepcopy(current)
del mutated["jobs"][retained]
check("reopen", "missing-job", recover(source, mutated, "publication"), "blocking", reason="missing_job")
mutated = deepcopy(current)
mutated["jobs"][retained]["id"] = mutated["jobs"][missing]["id"]
mutated["jobs"][retained]["url"] = mutated["jobs"][missing]["url"]
check("reopen", "duplicate-job", recover(source, mutated, "publication"), "blocking", reason="job_id")
source, current, _, _ = example(1)
check("reopen", "absent-screenshots", recover(source, current, "publication", "absent-screenshots"),
      "blocking", reason="source_archive")
```

## Interpretation

The restored third-attempt IDs are 161195233336 and 161195233351. With available fixture archives, both reopen orders select one lane and return jobs 161188608366 and 161181842357, using the source run for whichever lane already passed. The native partial retry fails the exact-attempt gate. The same-run selector's replay fails when the recorded archives are unavailable. Both-miss falls back to full coverage. A repeated timeout and an acquired test failure block the protected decision.

The adapter models the eligibility checks and a final verdict. For archive validation it builds the existing verifier's success envelope around a passing job, after separately checking the failed source envelope. Production has no such recovery verifier entry point. The fixtures validate archive format, upload receipts, digests, exact toolchain and suite inventory against synthetic archives. Candidate fields, chronological order and status are modeled records. Gate and publisher controls independently use their existing mocked transport. The replay does not establish actual reopen event attribution, source artifact survival across a reopen, or atomic protection against a later event racing the publisher's final status write. Those require validation before adopting a recovery path.
