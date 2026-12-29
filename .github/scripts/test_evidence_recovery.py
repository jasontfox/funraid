"""Independent offline recovery records for both observed lane orders."""

from contextlib import redirect_stdout, redirect_stderr
from copy import deepcopy
from datetime import timedelta
from functools import cache
import hashlib
from io import StringIO
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from urllib.parse import parse_qs, quote, urlsplit
from unittest.mock import patch

import ci_gate
import ci_shadow
import evidence
import pr_recovery
import publisher
import shadow_proof
from shadow_proof import recovery_proof
import test_evidence_verifier as archive_fixture
import verify_evidence

SOURCE, CURRENT, PUBLISHER = 52125920441, 52125920442, 52128012583
OWNER = {"id": 4161622, "login": "jasontfox"}
REPO = {"id": 1485204703, "full_name": "jasontfox/funraid", "owner": OWNER}
BRANCH = "feature/synthetic-recovery"
LINK = "https://github.com/jasontfox/funraid/actions/runs"
CHECK_ROOT = "https://api.github.com/repos/jasontfox/funraid/check-runs"
FAILURE = "The job was not acquired by Runner of type hosted even after multiple attempts"
CAPACITY = ("Due to capacity constraints, jobs targeting macOS arm64 runners may experience "
            "longer queue times.")
JOBS = {
    "26": (161188608366, 161181842287),
    "27": (161181842357, 161188608365),
}
time_at = archive_fixture.time_at


def job_link(run, job_id):
    return f"{LINK}/{run}/job/{job_id}"


def git(*args, input=None, **env):
    return subprocess.check_output(
        ["git", "--no-replace-objects", *args], cwd=evidence.ROOT, input=input,
        env={**os.environ, **env},
    ).decode().strip()


def commit(tree, name, *parents):
    arguments = [option for parent in parents for option in ("-p", parent)]
    return git("-c", "user.name=Recovery Fixtures", "-c", "user.email=fixtures@example.invalid",
               "commit-tree", tree, *arguments, "-m", name)


def lines_at(*entries):
    return "".join(f"{time_at(seconds)} {message}\n" for seconds, message in entries).encode()


def step(name, number, start, end, conclusion="success"):
    return dict(name=name, number=number, status="completed", conclusion=conclusion,
                started_at=time_at(start), completed_at=time_at(end))


class RecoveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.snapshots = {}
        # All objects and HEAD are fixed during this suite. Cache the real Git reads.
        identity_reads = patch.object(evidence, "_git", cache(evidence._git))
        identity_reads.start()
        cls.addClassCleanup(identity_reads.stop)
        cls.base = git("rev-parse", "HEAD")
        cls.base_tree = git("rev-parse", "HEAD^{tree}")
        with TemporaryDirectory() as path:
            env = {"GIT_INDEX_FILE": str(Path(path) / "index")}
            git("read-tree", cls.base, **env)
            blob = git("hash-object", "-w", "--stdin", input=b"SIMULATOR TEST INPUT\n")
            git("update-index", "--add", "--cacheinfo", "100644", blob, "recovery-fixture.txt", **env)
            cls.tree = git("write-tree", **env)
            workflow = git("show", f"{cls.base}:.github/workflows/internal-testflight.yml")
            blob = git("hash-object", "-w", "--stdin", input=(workflow + "\n# Changed policy\n").encode())
            git("update-index", "--cacheinfo", "100644", blob,
                ".github/workflows/internal-testflight.yml", **env)
            cls.policy_tree = git("write-tree", **env)
        cls.head = commit(cls.tree, "PR head", cls.base)
        cls.original_merge = commit(cls.tree, "First selector", cls.base, cls.head)
        cls.current_merge = commit(cls.tree, "Reopened selector", cls.base, cls.head)
        cls.reverse_merge = commit(cls.tree, "Parents reversed", cls.head, cls.base)
        cls.other_tree_merge = commit(cls.base_tree, "Different tree", cls.base, cls.head)
        cls.policy_head = commit(cls.policy_tree, "Policy PR head", cls.base)
        cls.policy_merge = commit(cls.policy_tree, "Policy PR merge", cls.base, cls.policy_head)

    def run_record(self, run_id, start, end, conclusion):
        return deepcopy(dict(
            id=run_id, run_attempt=1, workflow_id=456963401,
            path=".github/workflows/internal-testflight.yml",
            event="pull_request", name="Internal TestFlight",
            status="completed" if conclusion else "in_progress", conclusion=conclusion,
            repository=REPO, head_repository=REPO, actor=OWNER, triggering_actor=OWNER,
            head_sha=self.head, head_branch=BRANCH, pull_requests=[],
            created_at=time_at(start), run_started_at=time_at(start), updated_at=time_at(end),
        ))

    def job(self, run, name, job_id, conclusion, start, end, steps=()):
        return dict(
            name=name, id=job_id, run_id=run["id"], run_attempt=1, head_sha=run["head_sha"],
            status="completed" if conclusion is not None else "in_progress",
            conclusion=conclusion, started_at=time_at(start),
            completed_at=time_at(end) if conclusion is not None else None, steps=list(steps),
            runner_id=1000000001 if steps else 0, runner_name="GitHub Actions" if steps else "",
            html_url=job_link(run["id"], job_id),
        )

    def proof(self, record, lane, job_id, merge, start):
        run = record["attempt"]
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        with patch.object(archive_fixture, "RUN", run["id"]), \
                patch.object(archive_fixture, "START", archive_fixture.START + timedelta(seconds=start)):
            fixture = archive_fixture.Fixture(Path(directory.name), lane, attempt=1)
            fixture.job.update(id=job_id, head_sha=self.head, runner_name="GitHub Actions",
                               html_url=job_link(run["id"], job_id))
            fixture.manifest.update(evidence.identity(merge))
            fixture.commit, fixture.head = merge, self.head
            fixture.set_manifest()
            if lane == "26":
                fixture.set_archive("images", archive_fixture.zip_bytes(fixture.images.items()))
            if run["id"] == CURRENT:
                for kind, artifact in fixture.artifacts.items():
                    old_id = artifact["id"]
                    suffix = 1001 if lane == "27" else 1000
                    artifact["id"] += suffix
                    receipt = fixture.upload_logs[kind]
                    receipt[-1] = receipt[-1].replace(
                        f"Artifact ID is {old_id}", f"Artifact ID is {artifact['id']}",
                    )
            fixture.write()
        record["jobs"].append(fixture.job)
        record["logs"][job_id] = (Path(directory.name) / "job.log").read_bytes()
        for kind, artifact in fixture.artifacts.items():
            record["artifacts"].append(artifact)
            record["archives"][artifact["id"]] = fixture.archives[kind]
        return fixture

    def snapshot(self, retained="27", phase="publish"):
        key = retained, phase
        if key not in self.snapshots:
            snapshot = self.build_snapshot(retained, phase)
            self.snapshots[key] = snapshot, self.peer
        snapshot, self.peer = self.snapshots[key]
        return deepcopy(snapshot)

    def build_snapshot(self, retained, phase):
        missing = "26" if retained == "27" else "27"
        current_conclusion = "success" if phase in ("publish", "compare") else None
        old_run = self.run_record(SOURCE, 0, 440, "failure")
        new_run = self.run_record(CURRENT, 500, 910, current_conclusion)
        records = [
            dict(attempt=deepcopy(run), jobs=[], artifacts=[], logs={}, archives={},
                 checks={}, annotations={})
            for run in (old_run, new_run)
        ]
        old, new = records
        peer_id, missing_id = JOBS[retained][0], JOBS[missing][1]
        current_id = JOBS[missing][0]
        self.peer = self.proof(old, retained, peer_id, self.original_merge, 60)
        if phase != "select":
            self.proof(new, missing, current_id, self.current_merge, 550)
        cancelled = self.job(old_run, verify_evidence.JOB_NAMES[missing], missing_id,
                             "cancelled", 40, 400)
        check_url = f"{CHECK_ROOT}/{missing_id}"
        cancelled["check_run_url"] = check_url
        old["jobs"].append(cancelled)
        old["checks"][missing_id] = dict(id=missing_id, app={"id": 15368, "slug": "github-actions"},
                                  status="completed", conclusion="cancelled",
                                  details_url=job_link(SOURCE, missing_id),
                                  head_sha=self.head, html_url=job_link(SOURCE, missing_id),
                                  url=check_url, output={"annotations_count": 1})
        old["annotations"][missing_id] = [dict(annotation_level="failure", message=FAILURE)]
        skipped = self.job(new_run, verify_evidence.JOB_NAMES[retained], CURRENT * 10 + 9,
                           "skipped", 545, 545)
        if phase == "compare":
            self.proof(new, retained, CURRENT * 10 + 9, self.current_merge, 550)
        elif phase != "select":
            new["jobs"].append(skipped)
        marked = f"recover.{SOURCE}.1.{peer_id}"
        for index, (run, details, merge, offset) in enumerate(
            ((old_run, old, self.original_merge, 0), (new_run, new, self.current_merge, 500))
        ):
            source = index == 0
            selecting = not source and phase == "select"
            select_start = offset + 10
            coverage_start = offset + (411 if source else 360)
            selector = self.job(
                run, ci_gate.SELECT, run["id"] * 10 + 1, None if selecting else "success",
                select_start, select_start + 29,
                [step(verify_evidence.CHECKOUT, 2, select_start, select_start + 9),
                 step(ci_gate.SELECT, 3, select_start + 10, select_start + 28)],
            )
            selector_messages = [
                (select_start + 2, archive_fixture.CHECKOUT_LOG),
                (select_start + 2, merge),
            ]
            for lane in ("26", "27"):
                reuse = not source and phase in ("gate", "publish") and lane == retained
                selector_messages.append((
                    select_start + 15, ci_shadow.summary(
                        lane, self.tree, "Reuse" if reuse else "Fresh", "pending",
                        "verified_source" if reuse else "no_verified_source", run,
                        source=(old_run, {"job_id": peer_id}) if reuse else None,
                    ),
                ))
            details["logs"][selector["id"]] = lines_at(*selector_messages)
            details["jobs"].append(selector)
            if selecting:
                selector["steps"].pop()
                continue
            gate_result = "failure" if source else None if phase == "gate" else "success"
            gate = self.job(run, ci_gate.GATE, run["id"] * 10 + 2, gate_result,
                            coverage_start, coverage_start + 19,
                            [step(verify_evidence.CHECKOUT, 2, coverage_start, coverage_start + 4),
                             step(ci_gate.GATE, 3, coverage_start + 5, coverage_start + 18,
                                  gate_result)])
            if gate_result is None:
                gate["steps"][-1].update(status="in_progress", completed_at=None)
            details["jobs"].append(gate)
            coverage = [
                (coverage_start + 2, archive_fixture.CHECKOUT_LOG),
                (coverage_start + 2, merge),
            ]
            for lane in ("26", "27"):
                if source:
                    absent = lane == missing
                    coverage.append((
                        coverage_start + 10, ci_shadow.summary(
                            lane, self.tree, "Reject" if absent else "Fresh",
                            "unverified" if absent else "success",
                            "fresh_proof_rejected" if absent else "verified_proof", run,
                            {"job_id": missing_id if absent else peer_id},
                        ),
                    ))
                else:
                    value = marked if lane == retained and phase != "compare" else "fresh"
                    coverage.append((coverage_start + 10, f"FUNRAID_PROOF {lane} {value}"))
            if not source:
                coverage.append((coverage_start + 10, f"FUNRAID_MERGE {merge}"))
            details["logs"][gate["id"]] = lines_at(*coverage)
            if source or phase != "gate":
                for index, name in enumerate(ci_gate.DELIVERY):
                    details["jobs"].append(self.job(run, name, run["id"] * 10 + 3 + index,
                                                    "skipped", coverage_start + 19,
                                                    coverage_start + 19))

        pr = deepcopy(dict(number=137, state="open", user=OWNER, body="", merged=False,
                           base={"ref": "main", "sha": self.base, "repo": REPO},
                           head={"ref": BRANCH, "sha": self.head, "repo": REPO},
                           created_at=time_at(-60), merge_commit_sha=self.current_merge))
        protected = self.run_record(PUBLISHER, 445, 465, "failure")
        protected.update(workflow_id=468547338, path=".github/workflows/ci-shadow.yml",
                         event="workflow_run", head_branch="main", head_sha=self.base,
                         workflow_run=deepcopy(old_run))
        status = dict(id=761, context=publisher.CONTEXT, state="failure",
                      target_url=f"{LINK}/{PUBLISHER}", created_at=time_at(461),
                      updated_at=time_at(461), creator={"id": 41898282, "login": "github-actions[bot]"},
                      description="Simulator coverage rejected")
        return dict(
            now=archive_fixture.START + timedelta(seconds=920), pr=pr, pulls=[deepcopy(pr)],
            complete=True, main=self.base, merge=self.current_merge, checkout=self.current_merge,
            publisher=protected, runs=[old_run, new_run], statuses=[status],
            timeline=deepcopy([
                dict(id=347, event="closed", actor=OWNER, created_at=time_at(470)),
                dict(id=348, event="reopened", actor=OWNER, created_at=time_at(495), run_id=CURRENT),
            ]),
            by_run={SOURCE: old, CURRENT: new},
        )

    @staticmethod
    def job_named(snapshot, run, name):
        return next(job for job in snapshot["by_run"][run]["jobs"] if job["name"] == name)

    def evaluate(self, snapshot, phase="select", *, reader=None, **kwargs):
        if reader is None:
            reader = lambda: deepcopy(snapshot)
        return pr_recovery.evaluate(CURRENT, 1, phase, reader, **kwargs)

    def assert_decision(self, result, verdict, reason):
        self.assertEqual((result["verdict"], result["reason"]), (verdict, reason), result)
        if verdict in ("fresh", "ignore", "block"):
            self.assertIsNone(result["retained"])
            self.assertEqual(result["origins"], {})
            self.assertEqual(result["links"], {})

    def test_both_observed_orders_retain_and_verify_direct_origins(self):
        for retained, fresh in (("27", "26"), ("26", "27")):
            for phase in ("select", "compare", "gate", "publish"):
                with self.subTest(retained=retained, phase=phase):
                    snapshot = self.snapshot(retained, phase)
                    untouched = deepcopy(snapshot)
                    proposed = (retained, SOURCE, 1, JOBS[retained][0])
                    proof = self.evaluate(
                        snapshot, phase, reader=lambda: snapshot,
                        **({"proposed": proposed} if phase in ("gate", "publish") else {}),
                    )
                    pair = phase in ("gate", "publish")
                    self.assert_decision(proof, "verified" if pair else "retain",
                                         "pair_verified" if pair else "eligible")
                    self.assertEqual(proof["retained"], retained)
                    self.assertEqual(proof["pr"], 137)
                    self.assertEqual(proof["base"], self.base)
                    self.assertEqual(proof["head"], self.head)
                    self.assertEqual(proof["tree"], self.tree)
                    self.assertEqual(proof["source_merge"], self.original_merge)
                    self.assertEqual(proof["current_merge"], self.current_merge)
                    self.assertNotEqual(self.original_merge, self.current_merge)
                    origins = {retained: f"{SOURCE}.1.{JOBS[retained][0]}"}
                    links = {retained: job_link(SOURCE, JOBS[retained][0])}
                    if pair:
                        origins[fresh] = f"{CURRENT}.1.{JOBS[fresh][0]}"
                        links[fresh] = job_link(CURRENT, JOBS[fresh][0])
                    self.assertEqual(proof["origins"], origins)
                    self.assertEqual(proof["links"], links if pair else {})
                    self.assertEqual(snapshot, untouched)
                    self.assertEqual(snapshot["runs"][0]["conclusion"], "failure")

    def source_failures(self, changes):
        """Each mutation is applied to two pristine, otherwise eligible snapshots."""
        for name, mutate in changes.items():
            for phase in ("select", "publish"):
                with self.subTest(mutation=name, phase=phase):
                    snapshot = self.snapshot(phase=phase)
                    mutate(snapshot)
                    options = {"proposed": ("27", SOURCE, 1, JOBS["27"][0])}
                    result = self.evaluate(snapshot, phase, **(options if phase == "publish" else {}))
                    self.assert_decision(result, *(
                        ("fresh", "unavailable") if phase == "select" else ("block", "mismatch")
                    ))

    def test_source_identity_and_attribution_mutations(self):
        self.source_failures({
            "owner close": lambda s: s["timeline"][0]["actor"].update(id=321),
            "owner reopen": lambda s: s["timeline"][1]["actor"].update(login="another"),
            "unbound reopen": lambda s: s["timeline"][1].pop("run_id"),
            "forged reopen": lambda s: s["timeline"][1].update(run_id=SOURCE),
            "unattributable reopen": lambda s: s["timeline"].pop(),
            "out-of-order events": lambda s: s["timeline"].reverse(),
            "duplicate close": lambda s: s["timeline"].insert(0, deepcopy(s["timeline"][0])),
            "close before status": lambda s: s["timeline"][0].update(created_at=time_at(459)),
            "reopen after current run": lambda s: s["timeline"][1].update(created_at=time_at(501)),
            "missing protected status": lambda s: s["statuses"].clear(),
            "forged protected URL": lambda s: s["statuses"][0].update(target_url=f"{LINK}/{SOURCE}"),
            "wrong publisher branch": lambda s: s["publisher"].update(head_branch=BRANCH),
            "repeated publisher": lambda s: s["publisher"].update(run_attempt=2),
            "wrong publisher workflow": lambda s: s["publisher"].update(workflow_id=456963401),
            "wrong publisher source": lambda s: s["publisher"]["workflow_run"].update(id=CURRENT),
            "wrong status author": lambda s: s["statuses"][0].update(creator=deepcopy(OWNER)),
            "earlier success": lambda s: s["statuses"].append(dict(
                s["statuses"][0], id=7610, state="success", created_at=time_at(1),
            )),
            "pending competing publisher": lambda s: s["statuses"].append(dict(
                s["statuses"][0], id=7610, state="pending", created_at=time_at(550),
            )),
            "incomplete PR associations": lambda s: s["pulls"].clear(),
            "ambiguous PR associations": lambda s: s["pulls"].append(dict(s["pr"], number=139)),
            "no matching PR head": lambda s: s["pulls"][0]["head"].update(sha=self.base),
            "mismatched API PR record": lambda s: s["pulls"][0]["base"].update(ref="develop"),
            "conflicting source association": lambda s: s["runs"][0].update(
                pull_requests=[{"number": 138}],
            ),
            "non-owner source actor": lambda s: s["runs"][0]["actor"].update(id=19),
            "non-owner source triggering actor": lambda s: s["runs"][0]["triggering_actor"].update(
                id=19,
            ),
            "source workflow path": lambda s: s["runs"][0].update(path=".github/workflows/other.yml"),
            "source workflow id": lambda s: s["runs"][0].update(workflow_id=468547338),
            "source repository": lambda s: s["runs"][0]["repository"].update(id=7),
            "source head repository": lambda s: s["runs"][0]["head_repository"].update(id=7),
            "source attempt": lambda s: s["by_run"][SOURCE]["attempt"].update(run_attempt=2),
            "source succeeded": lambda s: s["runs"][0].update(conclusion="success"),
            "source still running": lambda s: s["runs"][0].update(status="in_progress"),
            "third predecessor": lambda s: s["runs"].insert(0, dict(
                s["runs"][0], id=SOURCE - 1, created_at=time_at(-45),
            )),
        })

    def change_source_checkout(self, snapshot, merge):
        logs = snapshot["by_run"][SOURCE]["logs"]
        selector = self.job_named(snapshot, SOURCE, ci_gate.SELECT)["id"]
        logs[selector] = logs[selector].replace(self.original_merge.encode(), merge.encode())

    def test_original_checkout_and_selector_must_match_ordered_parents_and_policy(self):
        self.source_failures({
            "checkout is not a merge": lambda s: self.change_source_checkout(s, self.head),
            "ordered parents reversed": lambda s: self.change_source_checkout(s, self.reverse_merge),
            "different merge tree": lambda s: self.change_source_checkout(s, self.other_tree_merge),
            "policy drift": lambda s: self.change_source_checkout(s, self.policy_merge),
            "selector failed": lambda s: self.job_named(s, SOURCE, ci_gate.SELECT).update(
                conclusion="failure",
            ),
            "source not fresh": lambda s: self.replace_log(
                s, SOURCE, ci_gate.SELECT, b"Fresh | actual pending", b"Reuse | actual pending",
            ),
            "missing selector log": lambda s: s["by_run"][SOURCE]["logs"].pop(
                self.job_named(s, SOURCE, ci_gate.SELECT)["id"],
            ),
        })

    def replace_log(self, snapshot, run, name, old, new):
        job_id = self.job_named(snapshot, run, name)["id"]
        logs = snapshot["by_run"][run]["logs"]
        self.assertIn(old, logs[job_id])
        logs[job_id] = logs[job_id].replace(old, new)

    def lane(self, snapshot, run, lane):
        return self.job_named(snapshot, run, verify_evidence.JOB_NAMES[lane])

    def test_source_failure_signals_and_canonical_check(self):
        self.source_failures({
            "missing source job": lambda s: s["by_run"][SOURCE]["jobs"].pop(),
            "duplicate source job": lambda s: s["by_run"][SOURCE]["jobs"].append(
                deepcopy(s["by_run"][SOURCE]["jobs"][0]),
            ),
            "duplicate source job ID": lambda s: s["by_run"][SOURCE]["jobs"][-1].update(
                id=s["by_run"][SOURCE]["jobs"][0]["id"],
            ),
            "gate did not fail": lambda s: self.job_named(s, SOURCE, ci_gate.GATE).update(
                conclusion="success",
            ),
            "gate step did not fail": lambda s: self.job_named(
                s, SOURCE, ci_gate.GATE,
            )["steps"][-1].update(conclusion="success"),
            "extra failed gate step": lambda s: self.job_named(s, SOURCE, ci_gate.GATE)["steps"].append(
                step("Unexpected failing step", 4, 429, 430, "failure"),
            ),
            "wrong gate rejection": lambda s: self.replace_log(
                s, SOURCE, ci_gate.GATE, b"fresh_proof_rejected", b"source_proof_rejected",
            ),
            "forged gate job link": lambda s: self.replace_log(
                s, SOURCE, ci_gate.GATE, f"/job/{JOBS['26'][1]}".encode(), b"/job/91",
            ),
            "source delivery executed": lambda s: self.job_named(
                s, SOURCE, ci_gate.DELIVERY[0],
            ).update(conclusion="success"),
            "acquired cancellation": lambda s: self.lane(s, SOURCE, "26").update(runner_id=321),
            "named runner": lambda s: self.lane(s, SOURCE, "26").update(runner_name="runner"),
            "missing runner ID": lambda s: self.lane(s, SOURCE, "26").pop("runner_id"),
            "missing runner name": lambda s: self.lane(s, SOURCE, "26").pop("runner_name"),
            "null runner": lambda s: self.lane(s, SOURCE, "26").update(runner_id=None),
            "boolean runner": lambda s: self.lane(s, SOURCE, "26").update(runner_id=False),
            "started cancellation": lambda s: self.lane(s, SOURCE, "26").update(
                steps=[step("Run full suite", 1, 60, 80, "failure")],
            ),
            "real test failure": lambda s: self.lane(s, SOURCE, "27").update(conclusion="failure"),
            "both jobs missing": lambda s: self.lane(s, SOURCE, "27").update(
                conclusion="cancelled", runner_id=0, runner_name="", steps=[],
            ),
            "forged job check URL": lambda s: self.lane(s, SOURCE, "26").update(
                check_run_url="https://example.invalid/repos/jasontfox/funraid/check-runs/100",
            ),
            "forged check details URL": lambda s: s["by_run"][SOURCE]["checks"][JOBS["26"][1]].update(
                details_url=job_link(CURRENT, JOBS["26"][1]),
            ),
            "wrong check app": lambda s: s["by_run"][SOURCE]["checks"][JOBS["26"][1]]["app"].update(id=141),
            "wrong check ID": lambda s: s["by_run"][SOURCE]["checks"][JOBS["26"][1]].update(id=101),
            "wrong check head": lambda s: s["by_run"][SOURCE]["checks"][JOBS["26"][1]].update(
                head_sha=self.original_merge,
            ),
            "wrong check conclusion": lambda s: s["by_run"][SOURCE]["checks"][JOBS["26"][1]].update(
                conclusion="failure",
            ),
            "ambiguous annotation": lambda s: self.add_annotation(s, "failure", FAILURE),
            "unexpected annotation": lambda s: self.add_annotation(s, "notice", "another issue"),
            "extra capacity notice": lambda s: (
                self.add_annotation(s, "notice", CAPACITY), self.add_annotation(s, "notice", CAPACITY)
            ),
            "no nonassignment annotation": lambda s: s["by_run"][SOURCE]["annotations"].clear(),
            "capacity notice alone": lambda s: s["by_run"][SOURCE]["annotations"][JOBS["26"][1]][0].update(
                annotation_level="notice", message=CAPACITY,
            ),
        })

    @staticmethod
    def add_annotation(snapshot, kind, message):
        source = snapshot["by_run"][SOURCE]
        check_id, = source["checks"]
        source["annotations"][check_id].append(dict(annotation_level=kind, message=message))
        source["checks"][check_id]["output"]["annotations_count"] += 1

    def test_optional_capacity_notice_does_not_supply_or_invalidate_timeout(self):
        snapshot = self.snapshot(phase="select")
        self.add_annotation(snapshot, "notice", CAPACITY)
        self.assert_decision(self.evaluate(snapshot), "retain", "eligible")

    def test_archive_identity_receipts_and_bytes_are_required(self):
        self.source_failures({
            "missing peer log": lambda s: s["by_run"][SOURCE]["logs"].pop(JOBS["27"][0]),
            "wrong peer checkout": lambda s: self.replace_log(
                s, SOURCE, verify_evidence.JOB_NAMES["27"],
                self.original_merge.encode(), self.current_merge.encode(),
            ),
            "nonhosted peer": lambda s: self.lane(s, SOURCE, "27").update(runner_id=0),
            "wrong peer attempt": lambda s: self.lane(s, SOURCE, "27").update(run_attempt=2),
            "wrong peer run": lambda s: self.lane(s, SOURCE, "27").update(run_id=CURRENT),
            "missing required step": lambda s: self.lane(s, SOURCE, "27")["steps"].pop(3),
            "failed required step": lambda s: self.lane(s, SOURCE, "27")["steps"][3].update(
                conclusion="failure",
            ),
            "absent archive": lambda s: s["by_run"][SOURCE]["archives"].clear(),
            "modified archive": lambda s: s["by_run"][SOURCE]["archives"].update({345: b"bad"}),
            "absent metadata": lambda s: s["by_run"][SOURCE]["artifacts"].clear(),
            "wrong artifact ID": lambda s: s["by_run"][SOURCE]["artifacts"][0].update(id=346),
            "wrong artifact digest": lambda s: s["by_run"][SOURCE]["artifacts"][0].update(
                digest="sha256:" + "0" * 64,
            ),
            "wrong artifact creation window": lambda s: s["by_run"][SOURCE]["artifacts"][0].update(
                created_at=time_at(0),
            ),
            "deleted artifact": lambda s: s["by_run"][SOURCE]["artifacts"][0].update(expired=True),
            "actual expiry reached": lambda s: s["by_run"][SOURCE]["artifacts"][0].update(
                expires_at=time_at(920),
            ),
            "duplicate archive metadata": lambda s: s["by_run"][SOURCE]["artifacts"].append(
                dict(s["by_run"][SOURCE]["artifacts"][0], id=346),
            ),
            "duplicate receipt": lambda s: self.replace_log(
                s, SOURCE, verify_evidence.JOB_NAMES["27"], b"Artifact ID is 345",
                b"Artifact ID is 345\n" + self.peer.upload_logs["evidence"][-1].encode(),
            ),
            "forged receipt": lambda s: self.replace_log(
                s, SOURCE, verify_evidence.JOB_NAMES["27"], b"Artifact ID is 345",
                b"Artifact ID is 347",
            ),
        })

    def test_existing_associations_and_empty_associations_are_checked_independently(self):
        for associated in ((SOURCE, CURRENT), (SOURCE,), (CURRENT,)):
            with self.subTest(associated=associated):
                snapshot = self.snapshot(phase="select")
                for run, record in zip(snapshot["runs"], (SOURCE, CURRENT)):
                    if record not in associated:
                        continue
                    association = [{"number": 137, "head": snapshot["pr"]["head"],
                                    "base": snapshot["pr"]["base"]}]
                    run["pull_requests"] = deepcopy(association)
                    snapshot["by_run"][record]["attempt"]["pull_requests"] = deepcopy(association)
                    if record == SOURCE:
                        snapshot["publisher"]["workflow_run"]["pull_requests"] = deepcopy(association)
                self.assert_decision(self.evaluate(snapshot), "retain", "eligible")
                snapshot["pulls"].append(dict(snapshot["pr"], number=138))
                expected = ("retain", "eligible") if len(associated) == 2 else ("fresh", "unavailable")
                self.assert_decision(self.evaluate(snapshot), *expected)

    def test_only_ordinary_success_with_predecessor_can_retain_at_comparison(self):
        for outcome in ("healthy only", "both ordinary jobs passed before reopen",
                        "assertion failed", "assertion failed despite run success"):
            with self.subTest(outcome=outcome):
                snapshot = self.snapshot(phase="compare")
                if outcome == "healthy only":
                    snapshot["runs"].pop(0)
                    snapshot["by_run"].pop(SOURCE)
                elif outcome == "both ordinary jobs passed before reopen":
                    snapshot["runs"][0]["conclusion"] = "success"
                    snapshot["by_run"][SOURCE]["attempt"]["conclusion"] = "success"
                else:
                    if outcome == "assertion failed":
                        snapshot["runs"][-1]["conclusion"] = "failure"
                        snapshot["by_run"][CURRENT]["attempt"]["conclusion"] = "failure"
                    self.lane(snapshot, CURRENT, "26").update(conclusion="failure")
                self.assert_decision(self.evaluate(snapshot, "compare"), "fresh", "unavailable")

    def rebuild_manifest(self, snapshot, retained, mutate):
        job_id = JOBS[retained][0]
        original = snapshot["by_run"][SOURCE]
        artifact = next(item for item in original["artifacts"] if item["id"] == 345)
        old_digest = artifact["digest"].removeprefix("sha256:")
        old_size = artifact["size_in_bytes"]
        manifest = deepcopy(self.peer.manifest)
        mutate(manifest)
        data = archive_fixture.zip_bytes([("evidence.json", json.dumps(manifest))])
        digest = hashlib.sha256(data).hexdigest()
        artifact.update(digest=f"sha256:{digest}", size_in_bytes=len(data))
        original["archives"][345] = data
        original["logs"][job_id] = original["logs"][job_id].replace(
            old_digest.encode(), digest.encode(),
        ).replace(f"Final size is {old_size} bytes".encode(), f"Final size is {len(data)} bytes".encode())

    def test_manifest_toolchain_targeted_inventory_and_images_are_checked(self):
        for mutation, mutate in {
            "toolchain": lambda m: m["environment"].update(xcode_build="wrong"),
            "full inventory": lambda m: m["suites"]["full"]["cases"].pop(),
            "targeted inventory": lambda m: m["suites"].pop("targeted"),
            "screenshot": lambda m: m["images"].pop(next(iter(m["images"]))),
            "lane": lambda m: m.update(lane="27"),
            "copied attempt": lambda m: m.update(attempt=2),
            "modelled test failure": lambda m: m["suites"]["targeted"]["cases"][0].update(
                outcome="failed",
            ),
        }.items():
            with self.subTest(mutation=mutation):
                snapshot = self.snapshot("26", "select")
                self.rebuild_manifest(snapshot, "26", mutate)
                self.assert_decision(self.evaluate(snapshot), "fresh", "unavailable")

    def test_original_proof_expiries_cannot_be_extended_by_metadata(self):
        for lane, artifact_id, days in (("26", 456, 7), ("27", 345, 30)):
            with self.subTest(lane=lane):
                snapshot = self.snapshot(lane, "select")
                source = snapshot["by_run"][SOURCE]
                artifact = next(item for item in source["artifacts"] if item["id"] == artifact_id)
                boundary = verify_evidence.timestamp(artifact["created_at"]) + timedelta(days=days)
                artifact["expires_at"] = (boundary + timedelta(days=1)).strftime("%Y-%m-%dT%H:%M:%SZ")
                options = dict(base=self.base, head=self.head, current_merge=self.current_merge)
                args = (source["attempt"], lane, self.original_merge, source["jobs"],
                        source["artifacts"], source["logs"][JOBS[lane][0]], source["archives"])
                proof = recovery_proof(*args, boundary - timedelta(seconds=1), **options)
                self.assertEqual(proof["job_id"], JOBS[lane][0])
                self.assertEqual(proof["expires_at"], boundary.isoformat().replace("+00:00", "Z"))
                self.assertEqual(proof["artifacts"][artifact["name"]], {
                    "id": artifact_id, "digest": artifact["digest"],
                })
                with self.assertRaises(ValueError):
                    recovery_proof(*args, boundary, **options)
                self.assertEqual(source["attempt"]["conclusion"], "failure")

    def test_invalid_current_blocks_before_source_eligibility(self):
        for name, mutate in {
            "PR closed": lambda s: s["pr"].update(state="closed"),
            "PR owner": lambda s: s["pr"]["user"].update(id=123),
            "PR fork": lambda s: s["pr"]["head"]["repo"].update(id=123),
            "PR base repository": lambda s: s["pr"]["base"]["repo"].update(id=123),
            "PR base branch": lambda s: s["pr"]["base"].update(ref="develop"),
            "PR head": lambda s: s["pr"]["head"].update(sha=self.base),
            "main advanced": lambda s: s.update(main=self.head),
            "disagreeing PR merge field": lambda s: s["pr"].update(merge_commit_sha=self.original_merge),
            "merge parents reversed": lambda s: s.update(merge=self.reverse_merge),
            "forged current checkout": lambda s: s.update(checkout=self.original_merge),
            "forged current selector log": lambda s: self.replace_log(
                s, CURRENT, ci_gate.SELECT, self.current_merge.encode(), self.original_merge.encode(),
            ),
            "run actor": lambda s: s["runs"][-1]["actor"].update(id=9),
            "run triggering actor": lambda s: s["runs"][-1].update(triggering_actor={"id": 9}),
            "run workflow": lambda s: s["runs"][-1].update(workflow_id=468547338),
            "run branch": lambda s: s["runs"][-1].update(head_branch="other"),
            "run PR association": lambda s: s["runs"][-1].update(pull_requests=[{"number": 139}]),
            "run attempt moved": lambda s: s["runs"][-1].update(run_attempt=2),
            "attempt record changed": lambda s: s["by_run"][CURRENT]["attempt"].update(run_attempt=2),
            "pagination incomplete": lambda s: s.update(complete=False),
            "pagination flag forged": lambda s: s.update(complete=1),
        }.items():
            with self.subTest(mutation=name):
                snapshot = self.snapshot(phase="select")
                mutate(snapshot)
                self.assert_decision(self.evaluate(snapshot), "block", "invalid_current")

    def test_invalid_api_arguments_and_reader_denial(self):
        snapshot = self.snapshot(phase="select")
        for run_id, attempt, phase in (
            (False, 1, "select"), (CURRENT, True, "select"), (CURRENT, 2, "select"),
            (CURRENT, 1, "dispatch"), ("52125920442", 1, "select"),
        ):
            with self.subTest(run=run_id, attempt=attempt, phase=phase):
                result = pr_recovery.evaluate(run_id, attempt, phase, lambda: snapshot)
                self.assert_decision(result, "block", "invalid_current")

        def denied():
            raise PermissionError("transport token should not appear in output")
        self.assert_decision(self.evaluate(snapshot, reader=denied), "fresh", "unavailable")
        self.assert_decision(self.evaluate(snapshot, "publish", reader=denied, proposed=(
            "27", SOURCE, 1, JOBS["27"][0],
        )), "block", "mismatch")

    def test_reviewed_policy_change_requires_fresh_checks(self):
        for acknowledgment, verdict, reason in [
            ("", "block", "invalid_current"),
            (f"CI policy reviewed: {self.head}", "block", "invalid_current"),
            (f"CI policy reviewed: {self.policy_head}\n" * 2, "block", "invalid_current"),
            (f"CI policy reviewed: {self.policy_head}", "fresh", "unavailable"),
        ]:
            with self.subTest(ack=acknowledgment):
                snapshot = self.snapshot(phase="select")
                self.replace_log(snapshot, CURRENT, ci_gate.SELECT, self.current_merge.encode(),
                                 self.policy_merge.encode())
                snapshot.update(merge=self.policy_merge, checkout=self.policy_merge)
                snapshot["pr"]["head"]["sha"] = self.policy_head
                snapshot["pr"]["merge_commit_sha"] = self.policy_merge
                snapshot["pr"]["body"] = acknowledgment
                snapshot["runs"][-1]["head_sha"] = self.policy_head
                snapshot["by_run"][CURRENT]["attempt"]["head_sha"] = self.policy_head
                for job in snapshot["by_run"][CURRENT]["jobs"]:
                    job["head_sha"] = self.policy_head
                self.assert_decision(self.evaluate(snapshot), verdict, reason)

    def test_post_selection_mismatch_and_second_miss_block(self):
        for name, mutate in {
            "retained job executed": lambda s: self.lane(s, CURRENT, "27").update(
                conclusion="success", runner_id=123,
            ),
            "retained job has runner": lambda s: self.lane(s, CURRENT, "27").update(runner_id=123),
            "fresh runner missing": lambda s: self.lane(s, CURRENT, "26").pop("runner_id"),
            "fresh runner never acquired": lambda s: self.lane(s, CURRENT, "26").update(runner_id=0),
            "repeat miss": lambda s: self.lane(s, CURRENT, "26").update(
                conclusion="cancelled", runner_id=0, runner_name="", steps=[],
            ),
            "fresh test failed": lambda s: self.lane(s, CURRENT, "26").update(conclusion="failure"),
            "missing fresh archive": lambda s: s["by_run"][CURRENT]["archives"].clear(),
            "missing fresh screenshots": lambda s: s["by_run"][CURRENT]["archives"].pop(1456),
            "publication gate failed": lambda s: self.job_named(s, CURRENT, ci_gate.GATE).update(
                conclusion="failure",
            ),
            "current delivery executed": lambda s: self.job_named(
                s, CURRENT, ci_gate.DELIVERY[1],
            ).update(conclusion="success"),
            "missing gate proof marker": lambda s: self.replace_log(
                s, CURRENT, ci_gate.GATE, b"FUNRAID_PROOF 26 fresh", b"unrelated log message",
            ),
            "duplicate gate proof marker": lambda s: self.replace_log(
                s, CURRENT, ci_gate.GATE, b"FUNRAID_PROOF 26 fresh",
                b"FUNRAID_PROOF 26 fresh\n" + lines_at((870, "FUNRAID_PROOF 26 fresh")).rstrip(),
            ),
            "forged recovered identity": lambda s: self.replace_log(
                s, CURRENT, ci_gate.GATE, f"recover.{SOURCE}".encode(),
                f"recover.{CURRENT}".encode(),
            ),
            "forged gate merge": lambda s: self.replace_log(
                s, CURRENT, ci_gate.GATE, f"FUNRAID_MERGE {self.current_merge}".encode(),
                f"FUNRAID_MERGE {self.original_merge}".encode(),
            ),
        }.items():
            with self.subTest(mutation=name):
                snapshot = self.snapshot()
                mutate(snapshot)
                self.assert_decision(self.evaluate(snapshot, "publish", proposed=(
                    "27", SOURCE, 1, JOBS["27"][0],
                )), "block", "mismatch")

        snapshot = self.snapshot()
        for proposed in (None, ("26", SOURCE, 1, JOBS["27"][0]),
                         ("27", SOURCE, True, JOBS["27"][0]),
                         ("27", SOURCE, 2, JOBS["27"][0]),
                         ("27", SOURCE, 1, JOBS["26"][1]),
                         ("27", CURRENT, 1, JOBS["27"][0])):
            with self.subTest(proposed=proposed):
                self.assert_decision(self.evaluate(snapshot, "publish", proposed=proposed),
                                     "block", "mismatch")

    def test_missing_archives_or_input_changes_on_reread(self):
        for phase in ("select", "gate", "publish"):
            mutations = {
                "denied": None,
                "expiry at equality": lambda s: s.update(now=s["now"] + timedelta(seconds=5)),
                "proof removed": lambda s: s["by_run"][SOURCE]["archives"].clear(),
                "PR changed": lambda s: s["pr"].update(state="closed"),
                "main changed": lambda s: s.update(main=self.head),
                "merge changed": lambda s: s.update(merge=self.reverse_merge),
                "status history changed": lambda s: s["statuses"].clear(),
                "truncated during reread": lambda s: s.update(complete=False),
                "clock moved backwards": lambda s: s.update(now=s["now"] - timedelta(seconds=1)),
            }
            for name, mutate in mutations.items():
                with self.subTest(phase=phase, mutation=name):
                    first = self.snapshot(phase=phase)
                    # Almost-expired proof is valid for the first read.
                    first["by_run"][SOURCE]["artifacts"][0]["expires_at"] = time_at(925)
                    second = deepcopy(first)
                    if mutate:
                        mutate(second)
                    calls = []

                    def reader():
                        calls.append(None)
                        if len(calls) == 1:
                            return first
                        if mutate is None:
                            raise PermissionError("permission denied")
                        return second

                    proposed = {} if phase == "select" else {
                        "proposed": ("27", SOURCE, 1, JOBS["27"][0]),
                    }
                    result = self.evaluate(first, phase, reader=reader, **proposed)
                    self.assertEqual(len(calls), 2)
                    invalid_current = name in {
                        "PR changed", "main changed", "merge changed", "truncated during reread",
                    }
                    if phase == "select":
                        expected = ("block", "invalid_current") if invalid_current else (
                            "fresh", "unavailable",
                        )
                    else:
                        expected = ("block", "mismatch")
                    self.assert_decision(result, *expected)

    def test_higher_attempt_and_newer_run_supersede_publish_even_on_final_read(self):
        for name, supersede in {
            "rerun": lambda s: s["runs"][-1].update(run_attempt=2),
            "newer pending": lambda s: s["runs"].append(self.run_record(CURRENT + 1, 915, 916, None)),
            "newer failure": lambda s: s["runs"].append(
                self.run_record(CURRENT + 1, 915, 916, "failure"),
            ),
        }.items():
            for late in (False, True):
                with self.subTest(mutation=name, final_read=late):
                    first = self.snapshot()
                    second = deepcopy(first)
                    supersede(second)
                    records = iter([first, second] if late else [second, second])
                    result = self.evaluate(first, "publish", reader=lambda: next(records), proposed=(
                        "27", SOURCE, 1, JOBS["27"][0],
                    ))
                    self.assert_decision(result, "ignore", "superseded")


HOSTILE = "synthetic-token ::error:: hostile GitHub data https://other.invalid/secret"
COMPARE_FIELDS = {
    "verdict", "reason", "pr", "base", "head", "tree", "source_merge", "current_merge",
    "retained", "origins", "links", "run_id", "attempt", "elapsed_ms", "gaps", "observations",
}
OBSERVATION_FIELDS = {
    "run_id", "attempt", "job_id", "lane", "url", "created_at", "started_at",
    "completed_at", "assigned", "outcome", "artifacts", "expires_at",
}
GAP_CODES = {
    "invalid_invocation", "transport", "timeline", "pagination", "candidate", "history",
    "reopen_link", "publisher_link", "check", "log", "archive", "proof", "status",
}
RUN_HISTORY = "actions/workflows/456963401/runs"
TRUSTED_MAIN = ci_shadow.trusted_main


class ObserverTransport:
    """Serve realistic API responses below the GET helper and reject unknown commands."""

    def __init__(self, snapshot, change=None):
        self.snapshot = snapshot
        self.change = change
        self.requests = []
        self.fetches = []
        self.reads = 0

    def trusted_main(self, env):
        self.reads += 1
        return TRUSTED_MAIN(env)

    def fetch(self, ref):
        self.fetches.append(ref)
        if ref == "refs/pull/137/merge":
            return self.snapshot["merge"]
        if ref in self.snapshot["fixture_commits"]:
            return ref
        raise AssertionError(f"unexpected fetch ref {ref!r}")

    def _response(self, path, query):
        snapshot = self.snapshot
        pr = snapshot["pr"]
        if path == "branches/main":
            return dict(name="main", protected=True, commit={"sha": snapshot["main"]})
        if path == f"branches/{quote(pr['head']['ref'], safe='')}":
            return dict(name=pr["head"]["ref"], commit={"sha": pr["head"]["sha"]})
        if path == "pulls":
            assert query["state"] == ["all"] and query["head"] == [f"jasontfox:{BRANCH}"]
            return snapshot["pulls"]
        if path == RUN_HISTORY:
            assert query["event"] == ["pull_request"] and query["head_sha"] == [pr["head"]["sha"]]
            return dict(workflow_runs=list(reversed(snapshot["runs"])), total_count=len(snapshot["runs"]))
        if path == f"issues/{pr['number']}/timeline":
            return snapshot["timeline"]
        if path == f"commits/{pr['head']['sha']}/statuses":
            return snapshot["statuses"]
        if path == f"actions/runs/{PUBLISHER}":
            return snapshot["publisher"]
        for run in snapshot["runs"]:
            run_id = run["id"]
            root = f"actions/runs/{run_id}"
            if path == root:
                return run
            record = snapshot["by_run"].get(run_id)
            if record is None:
                continue
            attempt = f"{root}/attempts/{run['run_attempt']}"
            if path == attempt:
                return record["attempt"]
            if path == f"{attempt}/jobs":
                return dict(jobs=record["jobs"], total_count=len(record["jobs"]))
            if path == f"{root}/artifacts":
                return dict(artifacts=record["artifacts"], total_count=len(record["artifacts"]))
            for job_id, log in record["logs"].items():
                if path == f"actions/jobs/{job_id}/logs":
                    return log
            for check_id, check in record["checks"].items():
                if path == f"check-runs/{check_id}":
                    return check
                if path == f"check-runs/{check_id}/annotations":
                    return record["annotations"][check_id]
            for archive_id, archive in record["archives"].items():
                if path == f"actions/artifacts/{archive_id}/zip":
                    return archive
        raise AssertionError(f"unexpected endpoint {path!r}")

    def read(self, command, limit, **kwargs):
        self.assert_read_only(command, kwargs)
        url = urlsplit(command[-1])
        path = url.path.removeprefix("repos/jasontfox/funraid/")
        query = parse_qs(url.query)
        self.requests.append((path, query, limit))
        if path == "pulls" or path.endswith(("/jobs", "/artifacts", "/timeline", "/statuses", "/annotations")):
            assert query.get("per_page") == ["100"] and "page" in query, (path, query)
        if path == RUN_HISTORY and query.get("per_page") != ["20"]:
            assert query.get("per_page") == ["100"] and "page" in query, query
        value = deepcopy(self._response(path, query))
        if self.change:
            value = self.change(path, query, value, self.reads)
        data = value if isinstance(value, bytes) else json.dumps(value).encode()
        if len(data) > limit:
            raise ValueError("response exceeds size limit")
        return data

    @staticmethod
    def assert_read_only(command, kwargs):
        assert not kwargs and command[:3] == ["gh", "api", "--hostname"], command
        assert command[3] == "github.com", command
        assert command[4:-1] in ([], ["--allow-escape-sequences"],
                                ["--method", "GET"], ["--allow-escape-sequences", "--method", "GET"]), command
        assert command[-1].startswith("repos/jasontfox/funraid/"), command
        assert "/dispatches" not in command[-1] and HOSTILE not in command[-1], command


class ObserverTests(unittest.TestCase):
    setUpClass = classmethod(RecoveryTests.setUpClass.__func__)
    run_record = RecoveryTests.run_record
    job = RecoveryTests.job
    proof = RecoveryTests.proof
    snapshot = RecoveryTests.snapshot
    build_snapshot = RecoveryTests.build_snapshot
    lane = RecoveryTests.lane
    job_named = staticmethod(RecoveryTests.job_named)

    def fixture(self, retained="27", *, first_run=False):
        snapshot = self.snapshot(retained, "compare")
        snapshot["fixture_commits"] = {self.original_merge, self.current_merge}
        for record in snapshot["pulls"]:
            record["id"] = 921
        if first_run:
            del snapshot["runs"][0], snapshot["by_run"][SOURCE]
            snapshot["statuses"].clear()
            snapshot["timeline"].clear()
        for run_id, entry in snapshot["by_run"].items():
            for job in entry["jobs"]:
                job["created_at"] = entry["attempt"]["created_at"]
                if job["name"] in verify_evidence.JOB_NAMES.values():
                    check_id = job["id"]
                    job["check_run_url"] = f"{CHECK_ROOT}/{check_id}"
                    entry["checks"].setdefault(check_id, dict(
                        id=check_id, app={"id": 15368, "slug": "github-actions"},
                        status="completed", conclusion=job["conclusion"],
                        details_url=job_link(run_id, check_id), html_url=job_link(run_id, check_id),
                        url=job["check_run_url"], head_sha=self.head, output={"annotations_count": 0},
                    ))
                    entry["annotations"].setdefault(check_id, [])
        return snapshot

    def compare(self, snapshot, *, change=None, arguments=None, event=None, env_changes=None):
        transport = ObserverTransport(snapshot, change)
        stdout, stderr = StringIO(), StringIO()
        with TemporaryDirectory() as directory:
            event_file = Path(directory) / "event.json"
            if event is None:
                event = dict(action="completed", repository=REPO,
                             workflow_run=next(r for r in snapshot["runs"] if r["id"] == CURRENT))
            event_file.write_bytes(event if isinstance(event, bytes) else json.dumps(event).encode())
            env = {
                "GITHUB_EVENT_NAME": "workflow_run", "GITHUB_EVENT_PATH": str(event_file),
                "GITHUB_REPOSITORY": "jasontfox/funraid", "GITHUB_REF": "refs/heads/main",
                "GITHUB_REF_PROTECTED": "true", "GITHUB_SHA": self.base, "GITHUB_WORKFLOW_SHA": self.base,
                "GITHUB_WORKFLOW_REF": "jasontfox/funraid/.github/workflows/ci-shadow.yml@refs/heads/main",
                "GITHUB_RUN_ID": str(PUBLISHER),
                **(env_changes or {}),
            }
            args = ["compare", "--run-id", str(CURRENT), "--attempt", "1"] if arguments is None else arguments
            with patch.object(shadow_proof, "_read", transport.read), \
                    patch.object(shadow_proof, "fetch", transport.fetch), \
                    patch.object(ci_shadow, "fetch", transport.fetch), \
                    patch.object(ci_shadow, "trusted_main", transport.trusted_main), \
                    patch.object(pr_recovery, "_observer_now", return_value=snapshot["now"]), \
                    redirect_stdout(stdout), redirect_stderr(stderr):
                status = pr_recovery.main(args, env)
        self.assertEqual(stderr.getvalue(), "")
        lines = stdout.getvalue().splitlines()
        self.assertEqual(len(lines), 1, lines)
        self.assertNotIn("synthetic-token", lines[0])
        self.assertNotIn("other.invalid", lines[0])
        result = json.loads(lines[0])
        self.assertEqual(set(result), COMPARE_FIELDS)
        self.assertIs(type(result["elapsed_ms"]), int)
        self.assertGreaterEqual(result["elapsed_ms"], 0)
        self.assertEqual(len(result["gaps"]), len(set(result["gaps"])))
        self.assertLessEqual(set(result["gaps"]), GAP_CODES)
        self.assertIn(result["verdict"], {"retain", "fresh", "ignore", "block"})
        if result["verdict"] != "retain":
            self.assertEqual((result["retained"], result["origins"], result["links"]), (None, {}, {}))
        for row in result["observations"]:
            self.assertEqual(set(row), OBSERVATION_FIELDS)
            self.assertIn(row["lane"], ("26", "27"))
            self.assertIs(type(row["assigned"]), bool)
            for key in ("run_id", "attempt", "job_id"):
                self.assertIs(type(row[key]), int)
                self.assertGreater(row[key], 0)
            self.assertEqual(row["url"], job_link(row["run_id"], row["job_id"]))
            for key in ("created_at", "started_at", "completed_at", "expires_at"):
                if row[key] is not None:
                    self.assertRegex(row[key], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|\+00:00)$")
            if row["outcome"] != "verified":
                self.assertEqual((row["artifacts"], row["expires_at"]), ({}, None))
            else:
                self.assertTrue(row["assigned"])
                self.assertTrue(row["artifacts"])
                self.assertIsNotNone(row["expires_at"])
        return status, result, transport

    def test_unique_native_links_compare_both_orders_with_original_proofs(self):
        for retained in ("26", "27"):
            with self.subTest(retained=retained):
                snapshot = self.fixture(retained)
                status, result, transport = self.compare(snapshot)
                self.assertEqual((status, result["verdict"], result["reason"]), (0, "retain", "eligible"), result)
                self.assertEqual((result["run_id"], result["attempt"], result["pr"]), (CURRENT, 1, 137))
                for key, value in {
                    "base": self.base, "head": self.head, "tree": self.tree,
                    "source_merge": self.original_merge, "current_merge": self.current_merge,
                }.items():
                    self.assertEqual(result[key], value)
                self.assertEqual(result["retained"], retained)
                self.assertEqual(result["origins"], {retained: f"{SOURCE}.1.{JOBS[retained][0]}"})
                self.assertEqual(result["links"], {})
                expected_rows = [(run, lane) for run in (SOURCE, CURRENT) for lane in ("26", "27")]
                self.assertEqual([(r["run_id"], r["lane"]) for r in result["observations"]], expected_rows)
                for row in result["observations"]:
                    job = self.lane(snapshot, row["run_id"], row["lane"])
                    for field in ("created_at", "started_at", "completed_at"):
                        self.assertEqual(verify_evidence.timestamp(row[field]), verify_evidence.timestamp(job[field]))
                    if row["run_id"] == SOURCE and row["lane"] != retained:
                        self.assertEqual((row["outcome"], row["assigned"]), ("unassigned", False))
                    else:
                        record = snapshot["by_run"][row["run_id"]]
                        expected = recovery_proof(
                            record["attempt"], row["lane"],
                            self.original_merge if row["run_id"] == SOURCE else self.current_merge,
                            record["jobs"], record["artifacts"], record["logs"][row["job_id"]],
                            record["archives"], snapshot["now"],
                            base=self.base, head=self.head, current_merge=self.current_merge,
                        )
                        self.assertEqual((row["outcome"], row["artifacts"]), ("verified", expected["artifacts"]))
                        self.assertEqual(verify_evidence.timestamp(row["expires_at"]),
                                         verify_evidence.timestamp(expected["expires_at"]))
                self.assertEqual(transport.reads, 2)
                self.assertIn(self.original_merge, transport.fetches)
                self.assertIn("refs/pull/137/merge", transport.fetches)

    def test_forged_prior_check_and_malformed_history_preclude_retention(self):
        for kind in ("forged check", "missing history identity"):
            with self.subTest(kind=kind):
                snapshot = self.fixture()
                if kind == "forged check":
                    fixture_check = snapshot["by_run"][SOURCE]["checks"][JOBS["27"][0]]
                    fixture_check["details_url"] = job_link(CURRENT, JOBS["27"][0])

                def change(path, query, value, reads):
                    if kind == "missing history identity" and path == RUN_HISTORY:
                        predecessor = next(run for run in value["workflow_runs"] if run["id"] == SOURCE)
                        predecessor.pop("head_repository")
                    return value

                status, result, _ = self.compare(snapshot, change=change)
                self.assertEqual(status, 0)
                if kind == "forged check":
                    self.assertEqual(result["verdict"], "fresh")
                    self.assertIn("check", result["gaps"])
                else:
                    self.assertEqual(result["verdict"], "block")
                    self.assertTrue(set(result["gaps"]) & {"candidate", "history"}, result)

    def test_first_run_healthy_and_first_run_nonassignment(self):
        snapshot = self.fixture(first_run=True)
        status, result, _ = self.compare(snapshot)
        self.assertEqual((status, result["verdict"]), (0, "fresh"), result)
        self.assertEqual([row["outcome"] for row in result["observations"]], ["verified", "verified"])

        snapshot = self.fixture()
        del snapshot["runs"][1], snapshot["by_run"][CURRENT]
        snapshot["statuses"].clear()
        snapshot["timeline"].clear()
        source = snapshot["runs"][0]
        snapshot["merge"] = self.original_merge
        for pr in [snapshot["pr"], *snapshot["pulls"]]:
            pr["merge_commit_sha"] = self.original_merge
        status, result, _ = self.compare(
            snapshot, arguments=["compare", "--run-id", str(SOURCE), "--attempt", "1"],
            event=dict(action="completed", repository=REPO, workflow_run=source),
        )
        self.assertEqual((status, result["verdict"]), (0, "fresh"), result)
        self.assertEqual([row["outcome"] for row in result["observations"]], ["unassigned", "verified"])

    def test_native_links_are_required_and_do_not_hide_fresh_proof(self):
        for code, mutate in (
            ("reopen_link", lambda s: s["timeline"][1].pop("run_id")),
            ("reopen_link", lambda s: s["timeline"][1].update(run_id=SOURCE)),
            ("reopen_link", lambda s: s["timeline"][1].update(actor={"id": 2132, "login": "jasontfox"})),
            ("reopen_link", lambda s: s["timeline"].append(dict(s["timeline"][1], id=349))),
            ("publisher_link", lambda s: s["publisher"].pop("workflow_run")),
            ("publisher_link", lambda s: s["publisher"]["workflow_run"].update(id=CURRENT)),
            ("status", lambda s: s["statuses"].clear()),
        ):
            with self.subTest(gap=code, mutation=mutate):
                snapshot = self.fixture()
                mutate(snapshot)
                status, result, transport = self.compare(snapshot)
                self.assertEqual((status, result["verdict"], result["reason"]), (0, "fresh", "unavailable"), result)
                self.assertIn(code, result["gaps"])
                self.assertEqual([row["outcome"] for row in result["observations"][-2:]], ["verified", "verified"])
                self.assertIn(f"issues/137/timeline", [path for path, _, _ in transport.requests])
                if code != "status":
                    self.assertIn(f"actions/runs/{PUBLISHER}", [path for path, _, _ in transport.requests])

    def test_failed_tests_and_superseded_candidates(self):
        snapshot = self.fixture()
        failed_job = self.lane(snapshot, CURRENT, "26")
        failed_job["conclusion"] = "failure"
        snapshot["by_run"][CURRENT]["checks"][failed_job["id"]]["conclusion"] = "failure"
        status, result, _ = self.compare(snapshot)
        self.assertEqual((status, result["verdict"]), (0, "fresh"), result)
        self.assertEqual(result["observations"][-2]["outcome"], "failed")

        for on_reread in (False, True):
            with self.subTest(on_reread=on_reread):
                snapshot = self.fixture()
                newer = self.run_record(CURRENT + 1, 915, 916, None)

                def change(path, query, value, reads):
                    if path == RUN_HISTORY and (not on_reread or reads >= 2):
                        value["workflow_runs"].insert(0, newer)
                        value["total_count"] += 1
                    return value

                status, result, _ = self.compare(snapshot, change=change)
                self.assertEqual((status, result["verdict"], result["reason"]), (0, "ignore", "superseded"), result)

    def test_both_current_proofs_are_required_on_each_read(self):
        for lane in ("26", "27"):
            for read in (1, 2):
                for kind in ("log", "archive", "absent"):
                    with self.subTest(lane=lane, read=read, kind=kind):
                        snapshot = self.fixture()
                        record = snapshot["by_run"][CURRENT]
                        job = self.lane(snapshot, CURRENT, lane)
                        archive = next(a for a in record["artifacts"] if a["name"] == f"simulator-{lane}-1")
                        target = {
                            "log": f"actions/jobs/{job['id']}/logs",
                            "archive": f"actions/artifacts/{archive['id']}/zip",
                            "absent": f"actions/runs/{CURRENT}/artifacts",
                        }[kind]

                        def change(path, query, value, reads):
                            if path != target or reads < read:
                                return value
                            if kind == "absent":
                                value["artifacts"].remove(archive)
                                value["total_count"] -= 1
                                return value
                            return b"" if kind == "log" else HOSTILE.encode()

                        status, result, transport = self.compare(snapshot, change=change)
                        self.assertEqual((status, result["verdict"], result["reason"]),
                                         (0, "fresh", "unavailable"), result)
                        self.assertGreaterEqual(transport.reads, read)
                        self.assertEqual(result["observations"][-2 if lane == "26" else -1]["outcome"], "unavailable")

    def test_denied_reads_are_visible_even_during_evaluator_reread(self):
        snapshot = self.fixture()
        endpoints = {
            "branches/main": "transport",
            f"branches/{quote(BRANCH, safe='')}": "transport",
            "pulls": "transport",
            RUN_HISTORY: "transport",
            f"actions/runs/{CURRENT}": "transport",
            f"actions/runs/{CURRENT}/attempts/1": "transport",
            f"actions/runs/{CURRENT}/attempts/1/jobs": "transport",
            f"actions/runs/{CURRENT}/artifacts": "transport",
            f"actions/jobs/{JOBS['26'][0]}/logs": "transport",
            "actions/artifacts/1456/zip": "transport",
            f"check-runs/{JOBS['26'][0]}": "transport",
            f"check-runs/{JOBS['26'][0]}/annotations": "transport",
            f"commits/{self.head}/statuses": "transport",
            "issues/137/timeline": "timeline",
            f"actions/runs/{PUBLISHER}": "transport",
        }
        for destination, gap in endpoints.items():
            for reread in (False, True):
                with self.subTest(path=destination, reread=reread):
                    def change(path, query, value, reads):
                        if path == destination and (not reread or reads >= 2):
                            raise PermissionError(HOSTILE)
                        return value

                    status, result, _ = self.compare(snapshot, change=change)
                    self.assertNotEqual(status, 0, result)
                    self.assertEqual((result["verdict"], result["reason"]), ("block", "invalid_current"))
                    self.assertIn(gap, result["gaps"])

    def test_pagination_rejects_inconsistent_duplicate_and_full_final_pages(self):
        for endpoint, wrapper in (
            ("pulls", None),
            (RUN_HISTORY, "workflow_runs"),
            (f"actions/runs/{CURRENT}/attempts/1/jobs", "jobs"),
            (f"actions/runs/{CURRENT}/artifacts", "artifacts"),
            (f"check-runs/{JOBS['26'][1]}/annotations", None),
            ("issues/137/timeline", None),
            (f"commits/{self.head}/statuses", None),
        ):
            for mutation in ("duplicates", "full terminal", "truncated"):
                if mutation == "duplicates" and "annotations" in endpoint:
                    continue
                if mutation == "truncated" and wrapper is None and "annotations" not in endpoint:
                    continue
                with self.subTest(endpoint=endpoint, mutation=mutation):
                    snapshot = self.fixture()

                    def change(path, query, value, reads):
                        if path != endpoint or query.get("per_page") != ["100"]:
                            return value
                        rows = value if wrapper is None else value[wrapper]
                        if mutation == "truncated":
                            return [] if wrapper is None else dict(value, total_count=len(rows) + 1)
                        if mutation == "duplicates":
                            rows.append(deepcopy(rows[0]))
                            return rows if wrapper is None else {wrapper: rows, "total_count": len(rows)}
                        page = int(query["page"][0])
                        rows = [dict(rows[0], id=page * 100 + offset) for offset in range(100)]
                        # Pull request pagination can deduplicate by its numeric PR number.
                        if path == "pulls":
                            for row in rows:
                                row["number"] = row["id"]
                        # Check annotations have no ID.
                        if "annotations" in path:
                            for row in rows:
                                row.pop("id")
                        return rows if wrapper is None else {wrapper: rows, "total_count": 1000}

                    status, result, _ = self.compare(snapshot, change=change)
                    self.assertNotEqual(status, 0, result)
                    self.assertEqual((result["verdict"], result["reason"]), ("block", "invalid_current"))
                    self.assertIn("pagination", result["gaps"])

    def test_invocation_and_byte_limits(self):
        too_large = 8 * verify_evidence.MIB + 1
        for options in (
            {"arguments": ["compare", "--run-id", str(CURRENT), "--attempt", "0"]},
            {"arguments": ["compare", "--run-id", "+1", "--attempt", "1"]},
            {"arguments": ["compare", "--run-id", "9" * 5000, "--attempt", "1"]},
            {"arguments": ["compare", "--run-id", str(SOURCE), "--attempt", "1"]},
            {"event": b" " * too_large},
            {"env_changes": {"GITHUB_WORKFLOW_REF": HOSTILE}},
            {"env_changes": {"GITHUB_WORKFLOW_SHA": HOSTILE}},
        ):
            with self.subTest(option=list(options)):
                status, result, _ = self.compare(self.fixture(), **options)
                self.assertNotEqual(status, 0)
                self.assertEqual((result["verdict"], result["reason"]), ("block", "invalid_current"))
                self.assertIn("invalid_invocation", result["gaps"])

        for destination, expected_limit in (
            ("issues/137/timeline", 8),
            (f"actions/jobs/{CURRENT * 10 + 1}/logs", 8),
            (f"actions/jobs/{JOBS['26'][0]}/logs", 64),
            ("actions/artifacts/1346/zip", 1),
            ("actions/artifacts/1456/zip", 8),
        ):
            with self.subTest(path=destination):
                def change(path, query, value, reads):
                    return b"x" * (expected_limit * verify_evidence.MIB + 1) if path == destination else value

                status, result, transport = self.compare(self.fixture(), change=change)
                self.assertNotEqual(status, 0, result)
                self.assertEqual((result["verdict"], result["reason"]), ("block", "invalid_current"))
                self.assertIn((destination, expected_limit * verify_evidence.MIB),
                              [(path, limit) for path, _, limit in transport.requests])

    def test_forged_urls_and_hostile_metadata_never_guide_reads_or_output(self):
        snapshot = self.fixture()
        for pr in [snapshot["pr"], *snapshot["pulls"]]:
            pr["body"] = HOSTILE
        snapshot["statuses"][0].update(target_url=f"https://other.invalid/actions/runs/{PUBLISHER}",
                                       description=HOSTILE)
        self.lane(snapshot, CURRENT, "26")["check_run_url"] = "https://other.invalid/check-runs/3"
        status, result, transport = self.compare(snapshot)
        self.assertEqual((status, result["verdict"]), (0, "fresh"), result)
        self.assertNotIn(f"actions/runs/{PUBLISHER}", [path for path, _, _ in transport.requests])
        self.assertNotIn("check-runs/3", [path for path, _, _ in transport.requests])


class ObserverWorkflowTests(unittest.TestCase):
    def test_read_only_observer_is_independent_of_unchanged_publisher(self):
        path = evidence.ROOT / ".github" / "workflows" / "ci-shadow.yml"
        publisher_bytes, separator, observe = path.read_bytes().partition(b"\n  observe:\n")
        self.assertTrue(separator, "missing observer job")
        # The reviewed ad67620 workflow, including the original publisher and permissions.
        self.assertEqual(hashlib.sha256(publisher_bytes).hexdigest(),
                         "a1a231885b6e5ee41f109fe7c9eeb31eaad65c1dc9cc6de449e4752d78a1d689")
        before = publisher_bytes.decode()
        guard = before.split("  publish:\n", 1)[1].split("    concurrency:\n", 1)[0]
        checkout = before.split("    steps:\n", 1)[1].split("      - name:", 1)[0]
        implementation = """    permissions:
      actions: read
      checks: read
      contents: read
      pull-requests: read
      statuses: read
    runs-on: ubuntu-latest
    timeout-minutes: 15
    steps:
"""
        command = """      - name: Observe simulator recovery evidence
        env:
          GH_TOKEN: ${{ github.token }}
          RUN_ID: ${{ github.event.workflow_run.id }}
          ATTEMPT: ${{ github.event.workflow_run.run_attempt }}
        run: python3 -B .github/scripts/pr_recovery.py compare --run-id "$RUN_ID" --attempt "$ATTEMPT"
"""
        self.assertEqual(observe.decode(), guard + implementation + checkout + command)


if __name__ == "__main__":
    unittest.main()
