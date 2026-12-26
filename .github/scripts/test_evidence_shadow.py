"""Offline tests for the CI shadow observer's gates and comparison."""

from copy import deepcopy
from datetime import datetime, timezone
import unittest
from unittest.mock import patch
from urllib.parse import unquote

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
        self.results = {
            lane: {"job_id": job, "commit": MERGE, "tree": TREE,
                   "cases": {"full": [[f"case-{lane}", "passed"]]}, "images": {"a": lane}}
            for lane, job in (("26", 100), ("27", 101))
        }
        self.old_results = {
            lane: dict(result, job_id=result["job_id"] - 20, commit=OLD_HEAD)
            for lane, result in self.results.items()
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
        if run["id"] == 8:
            return self.old_results[lane]
        if run["event"] == "push":
            self.assertEqual((commit, base, head), (BASE, None, None))
        else:
            self.assertEqual((commit, base, head), (MERGE, BASE, HEAD))
        return self.results[lane]

    def observe(self, prediction, reason, status=0):
        exit_status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual(exit_status, status, lines)
        self.assertTrue(any(f"| {prediction} |" in line and reason in line for line in lines), lines)
        return lines

    def test_identical_tree_at_different_commit_includes_verified_rerun(self):
        lines = self.observe("Reuse", "verified_match")
        self.assertIn("/runs/8/attempts/2", lines[0])
        self.assertIn("/runs/10/job/100", lines[0])
        self.assertIn("/runs/10/job/101", lines[1])
        self.assertIn("/runs/8/job/80", lines[0])
        self.assertIn("/runs/8/job/81", lines[1])
        self.assertTrue(all("verified_match" in line for line in lines))
        self.assertEqual([(call.args[0]["id"], call.args[1]) for call in self.proof.call_args_list],
                         [(10, "26"), (10, "27"), (8, "26"), (8, "27")])
        self.identity.assert_called_once_with(MERGE)
        self.assertEqual(self.branch_reads, {"main": 2, "develop": 2, "feature/topic": 2})

    def test_changed_tree(self):
        for result in self.old_results.values():
            result["tree"] = OLD_TREE
        self.observe("Fresh", "no_verified_source")

    def test_no_source(self):
        self.history.clear()
        self.observe("Fresh", "no_verified_source")

    def test_self_and_newer_sources_are_excluded(self):
        self.history[:] = [self.run, dict(self.old, updated_at=WHEN)]
        self.observe("Fresh", "no_verified_source")
        self.assertEqual(self.proof.call_count, 2)

    def test_oversize_source_search_loses_only_optimization(self):
        self.history[:] = [self.old] * 21
        self.observe("Fresh", "no_verified_source")
        self.assertEqual(self.proof.call_count, 2)

    def test_unusable_source_loses_only_optimization(self):
        def expired(run, *args):
            if run["id"] == 8:
                raise ValueError("private source detail")
            return self.verify(run, *args)

        self.proof.side_effect = expired
        lines = self.observe("Fresh", "no_verified_source")
        self.assertNotIn("private source detail", str(lines))

    def test_source_changed_after_verification(self):
        def changed(run, *args):
            if run["id"] == 8:
                self.old = dict(self.old, run_attempt=3)
            return self.verify(run, *args)

        self.proof.side_effect = changed
        self.observe("Fresh", "no_verified_source")

    def test_case_and_image_digest_mismatches(self):
        for field in ("cases", "images"):
            with self.subTest(field=field):
                self.old_results["26"] = dict(self.results["26"], job_id=80, commit=OLD_HEAD)
                self.old_results["26"][field] = {}
                lines = self.observe("Reject", "result_mismatch", 1)
                self.assertIn("Lane 26", lines[0])
                self.assertIn("result_mismatch", lines[0])
                self.assertIn("Lane 27", lines[1])
                self.assertIn("verified_match", lines[1])

    def test_current_proof_missing_or_carried(self):
        def missing(run, lane, *args):
            if lane == "27":
                raise ValueError("private proof detail")
            return self.verify(run, lane, *args)

        self.proof.side_effect = missing
        lines = self.observe("Reject", "invalid_current_proof", 1)
        self.assertIn("Lane 27", lines[0])
        self.assertNotIn("private proof detail", str(lines))
        self.assertEqual(self.proof.call_count, 2)
        self.assertFalse(any("status=success" in call.args[0] for call in self.api.call_args_list))

    def test_current_jobs_must_be_distinct(self):
        self.results["27"]["job_id"] = self.results["26"]["job_id"]
        self.observe("Reject", "invalid_current_proof", 1)

    def test_cancelled_current(self):
        self.run["conclusion"] = "cancelled"
        lines = self.observe("Reject", "unsuccessful_current_run", 1)
        self.assertIn("actual cancelled", lines[0])
        self.proof.assert_not_called()

    def test_current_fork(self):
        self.run["head_repository"] = dict(self.repo, id=2)
        self.observe("Reject", "invalid_event", 1)
        self.proof.assert_not_called()

    def test_wrong_workflow(self):
        self.event["workflow_run"]["workflow_id"] = 467233936
        self.observe("Reject", "invalid_event", 1)
        self.event["workflow_run"]["workflow_id"] = shadow.WORKFLOW_ID
        self.run["path"] = "other"
        self.observe("Reject", "invalid_event", 1)

    def test_stale_attempt(self):
        self.run["run_attempt"] += 1
        self.observe("Reject", "invalid_event", 1)

    def test_superseded_and_unrelated(self):
        self.recent.append(dict(self.run, id=11))
        status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual((status, lines), (0, ["- Ignored | superseded_completion"]))
        self.run.update(event="workflow_dispatch", actor={"login": "unrelated"})
        status, lines = shadow.observe(self.event, self.env, START)
        self.assertEqual((status, lines), (0, ["- Ignored | unrelated_completion"]))
        self.proof.assert_not_called()

    def test_base_moves_at_final_read(self):
        def moved(path):
            record = self.reply(path)
            if path == "branches/develop" and self.branch_reads["develop"] == 2:
                record["commit"]["sha"] = OLD_HEAD
            return record

        self.api.side_effect = moved
        self.observe("Reject", "invalid_final_identity", 1)

    def test_final_attempt_recheck(self):
        def moved(run, *args):
            if run["id"] == 8:
                self.run = dict(self.run, run_attempt=2)
            return self.verify(run, *args)

        self.proof.side_effect = moved
        self.observe("Reject", "invalid_final_identity", 1)

    def test_missing_merge(self):
        self.fetch.side_effect = ValueError("missing")
        self.observe("Reject", "invalid_current_target", 1)

    def test_policy_drift_and_pr_acknowledgements(self):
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

    def test_develop_push(self):
        self.run.update(event="push", head_sha=BASE, head_branch="develop")
        self.event["workflow_run"] = deepcopy(self.run)
        self.results["27"]["commit"] = BASE
        self.history.clear()
        lines = self.observe("Fresh", "no_verified_source")
        self.assertEqual(len(lines), 1)
        self.assertIn("Lane 27", lines[0])
        self.proof.assert_called_once_with(self.run, "27", BASE, None, None)

    def test_develop_requires_protection(self):
        def unprotected(path):
            record = self.reply(path)
            if path == "branches/develop":
                del record["protected"]
            return record

        self.api.side_effect = unprotected
        self.observe("Reject", "invalid_current_target", 1)
        self.proof.assert_not_called()

    def test_manual_promotion_observes_both_lanes_with_missing_actual(self):
        self.env["GITHUB_EVENT_NAME"] = "workflow_dispatch"
        self.event["inputs"] = {"pr": "1", "head": HEAD}
        self.pr["head"]["ref"] = "release/topic"
        self.pr["base"].update(sha=MAIN, ref="main")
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
