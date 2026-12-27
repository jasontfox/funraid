"""Exercise the staged coverage gate with offline GitHub and proof fixtures."""

from contextlib import ExitStack
from copy import deepcopy
from contextlib import redirect_stdout
from io import StringIO
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import ci_gate as gate
import ci_shadow as shadow
from test_evidence_shadow import BEFORE, WHEN


BASE = "a" * 40
HEAD = "b" * 40
MAIN = "c" * 40
MERGE = "d" * 40
TREE = "e" * 40
OLD_TREE = "f" * 40


class GateTests(unittest.TestCase):
    def setUp(self):
        contexts = ExitStack()
        self.addCleanup(contexts.close)
        owner = {"id": shadow.OWNER_ID, "login": shadow.OWNER}
        repo = {"id": shadow.REPOSITORY_ID, "full_name": shadow.REPOSITORY, "owner": owner}
        self.run = {
            **gate.ACTIVE, "id": 10, "run_attempt": 2, "workflow_id": shadow.WORKFLOW_ID,
            "path": shadow.WORKFLOW_PATH, "event": "pull_request", "head_sha": HEAD,
            "head_branch": "feature/topic", "repository": repo, "head_repository": repo,
            "actor": owner, "triggering_actor": owner, "created_at": WHEN, "updated_at": WHEN,
        }
        self.source = dict(self.run, **shadow.SUCCESS)
        self.source.update(id=8, run_attempt=1, created_at=BEFORE, updated_at=BEFORE)
        self.sources = [self.source]
        self.pr = {
            "number": 1, "state": "open", "user": owner, "body": "",
            "head": {"sha": HEAD, "ref": "feature/topic", "repo": repo},
            "base": {"sha": MAIN, "ref": "main", "repo": repo},
        }
        self.sha = MERGE
        self.checkout = MERGE
        temporary = contexts.enter_context(TemporaryDirectory())
        self.output = Path(temporary) / "output"
        self.env = {
            "GITHUB_RUN_ID": "10", "GITHUB_RUN_ATTEMPT": "2", "GITHUB_REPOSITORY": shadow.REPOSITORY,
            "GITHUB_EVENT_NAME": "pull_request", "GITHUB_SHA": MERGE, "GITHUB_OUTPUT": self.output,
            "LANE26": "fresh", "LANE27": "fresh",
        }
        self.records = [
            dict(shadow.SUCCESS, id=job_id, name=name, run_id=10, run_attempt=2, head_sha=HEAD)
            for job_id, name in enumerate((gate.SELECT, gate.JOB_NAMES["26"], gate.JOB_NAMES["27"],
                                           gate.GATE), start=100)
        ]
        self.from_source = {"26": 80, "27": 81}
        self.source_tree = TREE
        self.api = contexts.enter_context(patch.object(shadow, "api", side_effect=self.reply))
        contexts.enter_context(patch.object(shadow, "fetch", side_effect=lambda ref: self.sha
                                       if ref.startswith("refs/pull/") else ref))
        contexts.enter_context(patch.object(shadow, "merge_parents", side_effect=lambda _: [
            self.sha, self.pr["base"]["sha"], self.pr["head"]["sha"]
        ]))
        contexts.enter_context(patch.object(gate.evidence, "_git", side_effect=lambda *args:
                                       (self.checkout if args[-1] == "HEAD" else TREE).encode()))
        self.docs = contexts.enter_context(patch.object(gate.evidence, "docs_only", return_value=False))
        self.policy = contexts.enter_context(patch.object(gate.evidence, "same_policy", return_value=True))
        self.proof = contexts.enter_context(patch.object(gate, "proof", side_effect=self.result))
        self.historical = contexts.enter_context(patch.object(shadow, "proof", side_effect=self.result))
        self.sleep = contexts.enter_context(patch.object(gate, "sleep"))
        self.log = contexts.enter_context(patch.object(gate, "_download"))

    def reply(self, path):
        if path == "branches/main":
            return {"name": "main", "protected": True, "commit": {"sha": MAIN}}
        if path.startswith("branches/"):
            return {"name": self.pr["head"]["ref"], "commit": {"sha": self.pr["head"]["sha"]}}
        if path.startswith("pulls?state=open&head="):
            return [deepcopy(self.pr)]
        if path == "actions/runs/10":
            return deepcopy(self.run)
        if path == "actions/runs/8":
            return deepcopy(self.source)
        if path.startswith("actions/runs/10/attempts/2/jobs?"):
            return {"jobs": deepcopy(self.records), "total_count": len(self.records)}
        if path.startswith("actions/workflows/"):
            return {"workflow_runs": deepcopy(self.sources if "status=success" in path else [self.run])}
        if path == f"git/commits/{HEAD}" or path == f"git/commits/{BASE}":
            return {"tree": {"sha": self.source_tree}}
        raise AssertionError(path)

    def result(self, run, lane, commit=None, base=None, head=None, *, current=None, reviewed_commit=None):
        if run["id"] == 8:
            self.assertIsNone(current)
            return {"job_id": self.from_source[lane], "commit": HEAD, "tree": self.source_tree}
        self.assertEqual(current, (10, 2) if self.run["status"] == "in_progress" else None)
        parents = (self.pr["base"]["sha"], HEAD) if run["event"] == "pull_request" else (None, None)
        self.assertEqual((commit, base, head), (self.sha, *parents))
        return {"job_id": self.records[gate.LANES.index(lane) + 1]["id"], "commit": commit,
                "tree": TREE}

    def reused(self, lane):
        self.env[f"LANE{lane}"] = f"8.1.{self.from_source[lane]}"
        self.records[gate.LANES.index(lane) + 1].update(
            conclusion="skipped", runner_id=None, steps=[]
        )

    def test_select_mixed_with_single_snapshot(self):
        del self.from_source["27"]
        lines = gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=8.1.80\nlane27=fresh\n")
        self.assertIn("/runs/8/job/80", lines[0])
        self.assertEqual(sum("status=success" in call.args[0] for call in self.api.call_args_list), 1)

    def test_push_cannot_supply_reusable_proof_or_run_gate(self):
        self.source.update(event="push", head_branch="develop", head_sha=BASE)
        gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=fresh\nlane27=fresh\n")
        self.run.update(event="push", head_branch="develop", head_sha=BASE)
        self.env.update(GITHUB_EVENT_NAME="push", GITHUB_SHA=BASE)
        with self.assertRaises(ValueError):
            gate.select(self.env)

    def test_selection_fresh_for_history_error(self):
        self.sources.extend([self.source] * 20)
        lines = gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=fresh\nlane27=fresh\n")
        self.assertIn("history_unavailable", lines[0])

    def test_gate_fresh_mixed_and_reused(self):
        for lanes in ((), ("26",), ("26", "27")):
            with self.subTest(lanes=lanes):
                for lane in lanes:
                    self.reused(lane)
                lines = gate.gate(self.env)
                self.assertEqual(lines[:2], [f"FUNRAID_PROOF {lane} {self.env[f'LANE{lane}']}"
                                             for lane in gate.LANES])

    def test_source_changes_expiration_wrong_tree_or_job(self):
        self.reused("26")
        for source, tree, decision in (
            (None, TREE, "8.1.80"),
            (dict(self.source, updated_at=WHEN), TREE, "8.1.80"),
            (dict(self.source, run_attempt=2), TREE, "8.1.80"),
            (self.source, OLD_TREE, "8.1.80"),
            (self.source, TREE, "8.1.81"),
            (self.source, TREE, "10.2.80"),
        ):
            with self.subTest(source=source, tree=tree, decision=decision):
                self.sources[:] = [source] if source is not None else []
                self.source_tree = tree
                self.env["LANE26"] = decision
                with self.assertRaises(ValueError):
                    gate.gate(self.env)

    def test_reject_incomplete_or_carried_jobs(self):
        record = self.records.pop(1)
        with self.assertRaises(ValueError):
            gate.gate(self.env)
        self.records.append(dict(record, run_attempt=1))
        with self.assertRaises(ValueError):
            gate.gate(self.env)

    def test_reject_failed_selector_or_simulator(self):
        for job in self.records[:3]:
            with self.subTest(job=job["name"]), patch.dict(job, conclusion="failure"):
                with self.assertRaises(ValueError):
                    gate.gate(self.env)

    def test_fresh_proof_has_bounded_retries(self):
        def missing(run, lane, *args, **kwargs):
            if lane == "26":
                raise ValueError("missing proof")
            return self.result(run, lane, *args, **kwargs)

        self.proof.side_effect = missing
        with self.assertRaises(ValueError):
            gate.gate(self.env)
        self.assertEqual(self.proof.call_count, 4)
        self.assertEqual([call.args for call in self.sleep.call_args_list], [(10,), (10,)])

    def test_reject_stale_head_and_foreign_pr(self):
        with patch.dict(self.pr["head"], sha=BASE):
            with self.assertRaises(ValueError):
                gate.select(self.env)
        with patch.dict(self.pr["head"], repo={"id": 1, "full_name": "fork/funraid"}):
            with self.assertRaises(ValueError):
                gate.select(self.env)
        self.assertFalse(self.output.exists())

    def test_reject_ref_moved_during_proof_verification(self):
        def moved(run, lane, *args, **kwargs):
            result = self.result(run, lane, *args, **kwargs)
            if lane == "27":
                self.pr["head"]["sha"] = OLD_TREE
            return result

        self.proof.side_effect = moved
        with self.assertRaises(ValueError):
            gate.gate(self.env)

    def test_reject_skipped_lane_with_runner_or_steps(self):
        self.reused("26")
        for extra in ({"runner_id": 5}, {"runner_id": False}, {"steps": [{}]}):
            with self.subTest(extra=extra), patch.dict(self.records[1], extra):
                with self.assertRaises(ValueError):
                    gate.gate(self.env)

    def test_main_targets_feature_branch_and_rejects_wrong_base_and_association(self):
        self.assertEqual(gate.target(self.run)[:3], (MAIN, MAIN, 1))
        for base in ({"ref": "develop"}, {"sha": BASE}):
            with self.subTest(base=base), patch.dict(self.pr["base"], base):
                with self.assertRaises(ValueError):
                    gate.target(self.run)
        for records in ([{"number": 2}], [{"number": 1}, {"number": 1}],
                        [{"number": True}], None):
            with self.subTest(records=records), patch.dict(self.run, pull_requests=records):
                with self.assertRaises(ValueError):
                    gate.target(self.run)
        with patch.dict(self.run, pull_requests=[{"number": 1}]):
            self.assertEqual(gate.target(self.run)[2], 1)

    def test_rejects_reversed_ordered_merge_parents(self):
        with patch.object(shadow, "merge_parents", return_value=[MERGE, HEAD, MAIN]):
            with self.assertRaises(ValueError):
                gate.target(self.run)

    def test_docs_select_and_observe_without_proof(self):
        self.docs.return_value = True
        gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=docs\nlane27=docs\n")
        self.env.update(LANE26="docs", LANE27="docs")
        for record in self.records[1:3]:
            record.update(conclusion="skipped", steps=[], runner_id=None)
        self.assertEqual(gate.gate(self.env)[:2], ["FUNRAID_PROOF 26 docs", "FUNRAID_PROOF 27 docs"])
        self.complete()
        self.assertTrue(all("docs_only" in line for line in gate.observe(self.run)))
        self.proof.assert_not_called()
        self.historical.assert_not_called()
        self.assertIsNone(gate.DECISION.fullmatch("docs"))

    def test_docs_reject_forged_or_single_marker_and_improper_skip(self):
        self.env.update(LANE26="docs", LANE27="docs")
        for record in self.records[1:3]:
            record.update(conclusion="skipped", steps=[], runner_id=0)
        self.complete()
        with self.assertRaises(ValueError):
            gate.observe(self.run)
        self.docs.return_value = True
        for record, defect in ((self.records[1], {"runner_id": 5}),
                               (self.records[2], {"steps": [{}]}),
                               (self.records[2], {"conclusion": "success"})):
            with self.subTest(defect=defect), patch.dict(record, defect):
                with self.assertRaises(ValueError):
                    gate.observe(self.run)
        original = self.log.return_value
        for log in (original.replace(b"27 docs", b"27 fresh"), original.replace(b" docs", b" fresh")):
            with self.subTest(log=log), self.assertRaises(ValueError):
                self.log.return_value = log
                gate.observe(self.run)

    def test_release_named_branch_uses_the_same_docs_checks(self):
        self.run["head_branch"] = self.pr["head"]["ref"] = "release/topic"
        self.docs.return_value = True
        gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=docs\nlane27=docs\n")
        self.env.update(LANE26="docs", LANE27="docs")
        for record in self.records[1:3]:
            record.update(conclusion="skipped", runner_id=None, steps=[])
        self.complete()
        self.assertTrue(all("docs_only" in line for line in gate.observe(self.run)))
        self.docs.return_value = False
        with self.assertRaises(ValueError):
            gate.observe(self.run)

    def test_policy_drift_requires_single_ack_and_all_fresh(self):
        self.policy.side_effect = lambda left, _: left != MAIN
        exact = f"CI policy reviewed: {HEAD}"
        for body in ("", f"CI policy reviewed: {BASE}", f"{exact}\n{exact}"):
            self.pr["body"] = body
            with self.assertRaises(ValueError):
                gate.select(self.env)
        self.pr["body"] = exact
        lines = gate.select(self.env)
        self.assertEqual(self.output.read_text(), "lane26=fresh\nlane27=fresh\n")
        self.assertIn("policy_changed", lines[0])
        self.historical.assert_not_called()
        self.reused("26")
        with self.assertRaises(ValueError):
            gate.gate(self.env)

    def complete(self):
        self.run.update(shadow.SUCCESS)
        self.checkout = MAIN
        for job_id, name in enumerate(gate.DELIVERY, start=104):
            self.records.append(dict(status="completed", conclusion="skipped", steps=[], runner_id=None,
                                     id=job_id, name=name, run_id=10, run_attempt=2, head_sha=HEAD))
        self.log.return_value = "".join(
            f"{WHEN} FUNRAID_PROOF {lane} {self.env[f'LANE{lane}']}\n"
            for lane in gate.LANES
        ).encode() + f"{WHEN} FUNRAID_MERGE {self.sha}\n".encode()

    def test_protected_observer_for_completed_mixed_run(self):
        self.reused("27")
        self.complete()
        lines = gate.observe(self.run)
        self.assertIn("/runs/10/job/101", lines[0])
        self.assertIn("/runs/8/job/81", lines[1])
        self.log.assert_called_once_with("actions/jobs/103/logs", 8 * gate.MIB)
        self.policy.return_value = False
        self.pr["body"] = f"CI policy reviewed: {HEAD}"
        with self.assertRaisesRegex(ValueError, "^gate_observation_rejected$"):
            gate.observe(self.run)

    def test_observer_exposes_reused_sources_only_after_rechecks_pass(self):
        self.reused("27")
        self.complete()
        sources = []
        original_jobs = gate.jobs

        def changed_jobs(run, completed, *, observe=False):
            records = original_jobs(run, completed, observe=observe)
            if gate.jobs.call_count == 2:
                records[gate.SELECT]["id"] += 10
            return records

        with patch.object(gate, "jobs", side_effect=changed_jobs):
            with self.assertRaises(ValueError):
                gate.observe(self.run, sources=sources)
        self.assertEqual(sources, [])
        gate.observe(self.run, sources=sources)
        self.assertEqual(sources, [self.source])

    def test_observer_requires_exact_skipped_delivery_jobs(self):
        self.complete()
        for job in self.records[-2:]:
            for defect in ({"run_attempt": 1}, {"conclusion": "success"}, {"runner_id": 11},
                           {"steps": [{}]}, {"name": "extra job"}):
                with self.subTest(job=job["name"], defect=defect), patch.dict(job, defect):
                    with self.assertRaises(ValueError):
                        gate.observe(self.run)

    def test_protected_observer_opt_in_requires_exact_review_and_both_fresh(self):
        self.policy.return_value = False
        self.complete()
        for body in ("", f"CI policy reviewed: {BASE}",
                     f"CI policy reviewed: {HEAD}\nCI policy reviewed: {HEAD}"):
            with self.subTest(body=body), patch.dict(self.pr, body=body):
                with self.assertRaises(ValueError):
                    gate.observe(self.run)
        self.pr["body"] = f"CI policy reviewed: {HEAD}"
        self.checkout = MERGE
        with self.assertRaises(ValueError):
            gate.observe(self.run)
        self.proof.assert_not_called()
        self.checkout = MAIN
        self.assertEqual(len(gate.observe(self.run)), 2)
        self.assertEqual([call.kwargs for call in self.proof.call_args_list],
                         [{"reviewed_commit": MERGE}] * 2)
        with self.assertRaises(ValueError):
            gate.verify(self.run, gate.target(self.run), dict.fromkeys(gate.LANES, "fresh"),
                        gate.jobs(self.run, completed=True, observe=True), None, reviewed_commit=HEAD)

    def test_observer_rejects_missing_duplicate_or_stale_merge_marker(self):
        self.complete()
        original = self.log.return_value
        lane_lines, merge_line = original.rsplit(b"\n", 2)[:2]
        for data in (lane_lines + b"\n", original + merge_line + b"\n",
                     original.replace(MERGE.encode(), OLD_TREE.encode())):
            with self.subTest(log=data):
                self.log.return_value = data
                with self.assertRaises(ValueError):
                    gate.observe(self.run)
        self.proof.assert_not_called()

    def test_reject_duplicate_or_malformed_markers(self):
        self.complete()
        original = self.log.return_value
        for line in (f"{WHEN} FUNRAID_PROOF 26 fresh\n",
                     f"{WHEN} FUNRAID_PROOF 27 08.1.81\n",
                     "FUNRAID_PROOF 26 fresh\n"):
            with self.subTest(line=line):
                self.log.return_value = original + line.encode()
                with self.assertRaisesRegex(ValueError, "^gate_observation_rejected$"):
                    gate.observe(self.run)

    def test_cli_emits_fixed_failure_and_sanitized_lane_summary(self):
        self.records[1]["conclusion"] = "arbitrary remote text"
        summary = self.output.with_name("summary")
        env = {key: str(value) for key, value in self.env.items()}
        with patch.dict(os.environ, dict(env, GITHUB_STEP_SUMMARY=str(summary)), clear=True):
            with patch.object(sys, "argv", ["ci_gate.py", "select"]), redirect_stdout(StringIO()):
                self.assertEqual(gate.main(), 0)
            with patch.object(sys, "argv", ["ci_gate.py", "gate"]), redirect_stdout(StringIO()) as out:
                self.assertEqual(gate.main(), 1)
                self.assertNotIn("FUNRAID_PROOF", out.getvalue())
                self.assertNotIn("arbitrary remote text", out.getvalue())
                self.assertIn("fresh_proof_rejected", out.getvalue())
                self.assertIn("Lane 27 |", out.getvalue())
        self.assertIn("fresh_proof_rejected", summary.read_text())


if __name__ == "__main__":
    unittest.main()
