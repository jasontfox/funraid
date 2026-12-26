"""Offline tests for the CI shadow observer's gates and comparison."""

from copy import deepcopy
from datetime import datetime, timezone
import unittest
from unittest.mock import patch
from urllib.parse import unquote

import ci_gate
import ci_shadow as shadow

MAIN, BASE, HEAD, MERGE, TREE, OLD_HEAD, OLD_TREE = (ch * 40 for ch in "abcdef0")
START = datetime(2026, 12, 25, 12, tzinfo=timezone.utc)
WHEN = "2026-12-25T10:00:00Z"
BEFORE = "2026-12-25T09:00:00Z"


class ShadowTests(unittest.TestCase):
    def setUp(self):
        owner = {"login": shadow.OWNER, "id": shadow.OWNER_ID}
        self.repo = {"id": shadow.REPOSITORY_ID, "full_name": shadow.REPOSITORY, "owner": owner}
        self.env = {
            "GITHUB_REPOSITORY": shadow.REPOSITORY, "GITHUB_REF": "refs/heads/main",
            "GITHUB_REF_PROTECTED": "true", "GITHUB_SHA": MAIN,
            "GITHUB_EVENT_NAME": "workflow_run", "GITHUB_ACTOR": shadow.OWNER,
            "GITHUB_TRIGGERING_ACTOR": shadow.OWNER,
        }
        self.run = {
            **shadow.SUCCESS, "id": 10, "workflow_id": shadow.WORKFLOW_ID,
            "path": shadow.WORKFLOW_PATH, "run_attempt": 1, "event": "pull_request",
            "head_sha": HEAD, "head_branch": "feature/topic", "repository": self.repo,
            "head_repository": self.repo, "actor": owner, "triggering_actor": owner,
            "created_at": WHEN, "updated_at": WHEN,
        }
        self.old = dict(self.run, id=8, run_attempt=2, head_sha=OLD_HEAD, created_at=BEFORE,
                        updated_at=BEFORE)
        self.pr = {
            "number": 1, "state": "open", "user": owner, "body": "",
            "head": {"sha": HEAD, "ref": "feature/topic", "repo": self.repo},
            "base": {"sha": BASE, "ref": "develop", "repo": self.repo},
        }
        self.event = {"repository": self.repo, "workflow_run": deepcopy(self.run)}
        self.old_results = {
            lane: {"job_id": job, "commit": OLD_HEAD, "tree": TREE}
            for lane, job in (("26", 80), ("27", 81))
        }
        self.recent = [self.run]
        self.history = [self.old]
        self.branch_reads = {}
        self.patch(shadow.evidence, "_git", return_value=MAIN.encode())
        self.same_policy = self.patch(shadow.evidence, "same_policy", return_value=True)
        self.identity = self.patch(shadow.evidence, "identity", return_value={"tree": TREE})
        self.parents = self.patch(shadow, "merge_parents", side_effect=lambda _: [
            MERGE, self.pr["base"]["sha"], HEAD
        ])
        self.fetch = self.patch(shadow, "fetch", side_effect=lambda ref: MERGE if ref.startswith(
            "refs/pull/"
        ) else ref)
        self.api = self.patch(shadow, "api", side_effect=self.reply)
        self.proof = self.patch(shadow, "proof", side_effect=self.verify)
        self.gate_lines = ["- Verified coverage for lane 26", "- Verified coverage for lane 27"]
        self.gate = self.patch(ci_gate, "observe", return_value=self.gate_lines)

    def patch(self, target, name, **kwargs):
        patcher = patch.object(target, name, **kwargs)
        self.addCleanup(patcher.stop)
        return patcher.start()

    def reply(self, path):
        if path.startswith("branches/"):
            encoded = path.split("/", 1)[1]
            branch = unquote(encoded)
            self.branch_reads[branch] = self.branch_reads.get(branch, 0) + 1
            sha = {"main": MAIN, "develop": BASE}.get(branch, HEAD)
            return {"name": branch, "protected": True, "commit": {"sha": sha}}
        if path.startswith("pulls?"):
            self.assertIn("head=jasontfox%3Afeature%2Ftopic", path)
            return [self.pr]
        if path == "pulls/1":
            return self.pr
        if path == "actions/runs/10":
            return self.run
        if path == "actions/runs/8":
            return self.old
        if path.startswith("actions/workflows/"):
            self.assertTrue(path.startswith(f"actions/workflows/{shadow.WORKFLOW_ID}/runs?per_page=20&"))
            return {"workflow_runs": self.history if "status=success" in path else self.recent}
        if path == f"git/commits/{OLD_HEAD}":
            return {"tree": {"sha": OLD_TREE}}
        raise AssertionError(path)

    def verify(self, run, lane, commit=None, base=None, head=None):
        self.assertEqual(run["id"], 8)
        self.assertEqual((commit, base, head), (None, None, None))
        return self.old_results[lane]

    def manual(self):
        self.env["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        self.event["inputs"] = {"pr": "1", "head": HEAD}
        self.pr["head"]["ref"] = "release/topic"
        self.pr["base"].update(sha=MAIN, ref="main")

    def observe(self, prediction, reason, status=0):
        exit_status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual(exit_status, status, lines)
        self.assertTrue(any(f"| {prediction} |" in line and reason in line for line in lines), lines)
        return lines

    def test_manual_identical_tree_at_different_commit_includes_verified_rerun(self):
        self.manual()
        lines = self.observe("Reuse", "current_result_and_images_unavailable")
        self.assertIn("/runs/8/attempts/2", lines[0])
        self.assertIn("/runs/8/job/80", lines[0])
        self.assertIn("/runs/8/job/81", lines[1])
        self.assertTrue(all("current unavailable" in line for line in lines))
        self.assertEqual([(call.args[0]["id"], call.args[1]) for call in self.proof.call_args_list],
                         [(8, "26"), (8, "27")])
        self.identity.assert_called_once_with(MERGE)
        self.gate.assert_not_called()

    def test_manual_changed_tree(self):
        self.manual()
        for result in self.old_results.values():
            result["tree"] = OLD_TREE
        self.observe("Fresh", "no_verified_source")

    def test_manual_no_source(self):
        self.manual()
        self.history.clear()
        self.observe("Fresh", "no_verified_source")

    def test_manual_excludes_sources_at_the_cutoff(self):
        self.manual()
        at_cutoff = START.isoformat().replace("+00:00", "Z")
        self.history[:] = [dict(self.old, updated_at=at_cutoff)]
        self.observe("Fresh", "no_verified_source")
        self.proof.assert_not_called()

    def test_manual_oversize_source_search_loses_only_optimization(self):
        self.manual()
        self.history[:] = [self.old] * 21
        self.observe("Fresh", "no_verified_source")
        self.proof.assert_not_called()

    def test_manual_unusable_source_loses_only_optimization(self):
        self.manual()
        self.proof.side_effect = ValueError("private source detail")
        lines = self.observe("Fresh", "no_verified_source")
        self.assertNotIn("private source detail", str(lines))

    def test_manual_source_changed_after_verification(self):
        self.manual()

        def changed(run, *args):
            self.old = dict(self.old, run_attempt=3)
            return self.verify(run, *args)

        self.proof.side_effect = changed
        self.observe("Fresh", "no_verified_source")

    def test_completed_pr_and_push_route_refreshed_run_to_gate(self):
        for event in ("pull_request", "push"):
            with self.subTest(event=event):
                self.run["event"] = event
                if event == "push":
                    self.run.update(head_sha=BASE, head_branch="develop")
                    self.event["workflow_run"]["head_sha"] = BASE
                self.branch_reads.clear()
                self.gate.reset_mock()

                def observe_gate(run):
                    self.assertIs(run, self.run)
                    self.assertEqual(self.branch_reads, {"main": 1})
                    return self.gate_lines

                self.gate.side_effect = observe_gate
                result = shadow.observe(self.event, self.env, START)
                self.assertEqual(result, (0, self.gate_lines))
                self.assertEqual(self.branch_reads, {"main": 2})
                self.gate.assert_called_once_with(self.run)
                self.proof.assert_not_called()

    def test_gate_rejection_uses_fixed_summary(self):
        self.gate.side_effect = ValueError("private proof detail")
        lines = self.observe("Reject", "gate_observation_rejected", 1)
        self.assertNotIn("private proof detail", str(lines))

    def test_cancelled_current(self):
        self.run["conclusion"] = "cancelled"
        lines = self.observe("Reject", "unsuccessful_current_run", 1)
        self.assertIn("actual cancelled", lines[0])
        self.gate.assert_not_called()

    def test_current_fork(self):
        self.run["head_repository"] = dict(self.repo, id=2)
        self.observe("Reject", "invalid_event", 1)
        self.gate.assert_not_called()

    def test_wrong_workflow(self):
        self.event["workflow_run"]["workflow_id"] = 467233936
        self.observe("Reject", "invalid_event", 1)
        self.event["workflow_run"]["workflow_id"] = shadow.WORKFLOW_ID
        self.run["path"] = "other"
        self.observe("Reject", "invalid_event", 1)

    def test_stale_attempt(self):
        self.run["run_attempt"] += 1
        self.observe("Reject", "invalid_event", 1)
        self.gate.assert_not_called()

    def test_superseded_and_unrelated(self):
        self.recent.append(dict(self.run, id=11))
        status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual((status, lines), (0, ["- Ignored | superseded_completion"]))
        self.run.update(event="workflow_dispatch", actor={"login": "unrelated"})
        status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual((status, lines), (0, ["- Ignored | unrelated_completion"]))
        self.gate.assert_not_called()

    def test_main_moves_at_final_read(self):
        def moved(path):
            record = self.reply(path)
            if path == "branches/main" and self.branch_reads["main"] == 2:
                record["commit"]["sha"] = OLD_HEAD
            return record

        self.api.side_effect = moved
        self.observe("Reject", "invalid_final_identity", 1)

    def test_manual_missing_merge(self):
        self.manual()
        self.fetch.side_effect = ValueError("missing")
        self.observe("Reject", "invalid_current_target", 1)

    def test_manual_policy_drift_and_pr_acknowledgements(self):
        self.manual()
        self.same_policy.return_value = False
        exact = f"CI policy reviewed: {HEAD}"
        for text in ("", f"CI policy reviewed: {BASE}", f"{exact}\n{exact}"):
            with self.subTest(text=text):
                self.pr["body"] = text
                self.observe("Reject", "invalid_current_target", 1)
        self.pr["body"] = exact
        self.observe("Fresh", "policy_changed")
        self.identity.side_effect = ValueError("unexpected trusted policy")
        self.observe("Reject", "invalid_current_policy", 1)

    def test_develop_requires_protection(self):
        def unprotected(path):
            record = self.reply(path)
            if path == "branches/develop":
                del record["protected"]
            return record

        self.api.side_effect = unprotected
        with self.assertRaisesRegex(ValueError, "branch_protection"):
            shadow.branch_tip("develop")

    def test_manual_promotion_observes_both_lanes_with_missing_actual(self):
        self.manual()
        lines = self.observe("Reuse", "current_result_and_images_unavailable")
        self.assertEqual(len(lines), 2)
        self.assertIn("Lane 26", lines[0])
        self.assertIn("Lane 27", lines[1])
        self.assertIn("/runs/8/job/80", lines[0])
        self.assertIn("/runs/8/job/81", lines[1])
        self.assertTrue(all("current unavailable" in line for line in lines))
        self.assertTrue(all("actual unavailable" in line for line in lines))
        for key in ("GITHUB_ACTOR", "GITHUB_TRIGGERING_ACTOR"):
            with self.subTest(key=key), patch.dict(self.env, {key: "unrelated"}):
                self.observe("Reject", "invalid_current_target", 1)


if __name__ == "__main__":
    unittest.main()
