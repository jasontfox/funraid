"""Offline fixtures for protected run and pull identity."""

from copy import deepcopy
import unittest
from unittest.mock import patch
from urllib.parse import unquote

import ci_shadow as shadow

MAIN, BASE, HEAD, MERGE, TREE, OLD_HEAD, OLD_TREE, NEXT_MERGE = (ch * 40 for ch in "abcdef01")
WHEN = "2026-12-25T10:00:00Z"
BEFORE = "2026-12-25T09:00:00Z"


class ShadowFixture:
    def setUp(self):
        owner = {"login": shadow.OWNER, "id": shadow.OWNER_ID}
        self.repo = {"id": shadow.REPOSITORY_ID, "full_name": shadow.REPOSITORY, "owner": owner}
        self.env = {
            "GITHUB_REPOSITORY": shadow.REPOSITORY, "GITHUB_REF": "refs/heads/main",
            "GITHUB_REF_PROTECTED": "true", "GITHUB_SHA": MAIN,
            "GITHUB_EVENT_NAME": "workflow_run", "GITHUB_RUN_ID": "90",
            "GITHUB_WORKFLOW_SHA": MAIN,
            "GITHUB_WORKFLOW_REF": f"{shadow.REPOSITORY}/.github/workflows/ci-shadow.yml@refs/heads/main",
        }
        self.run = {
            **shadow.SUCCESS, "id": 10, "workflow_id": shadow.WORKFLOW_ID,
            "path": shadow.WORKFLOW_PATH, "run_attempt": 1, "event": "pull_request",
            "head_sha": HEAD, "head_branch": "feature/topic", "repository": self.repo,
            "head_repository": self.repo, "actor": owner, "triggering_actor": owner,
            "created_at": WHEN, "updated_at": WHEN,
        }
        self.old = dict(self.run, id=8, run_attempt=2, head_sha=OLD_HEAD,
                        created_at=BEFORE, updated_at=BEFORE)
        self.pr = {
            "number": 1, "state": "open", "user": owner, "body": "", "created_at": BEFORE,
            "head": {"sha": HEAD, "ref": "feature/topic", "repo": self.repo},
            "base": {"sha": MAIN, "ref": "main", "repo": self.repo},
        }
        self.event = {"action": "completed", "repository": self.repo,
                      "workflow_run": deepcopy(self.run)}
        self.other_pulls = []
        self.recent = [self.run]
        self.history = [self.old]
        self.tips = {"main": MAIN, "feature/topic": HEAD}
        self.merge = MERGE
        self.git = self.patch(shadow.evidence, "_git", return_value=MAIN.encode())
        self.same_policy = self.patch(shadow.evidence, "same_policy", return_value=True)
        self.parents = self.patch(shadow, "merge_parents", side_effect=lambda merge: [merge, MAIN, HEAD])
        self.fetch = self.patch(shadow, "fetch", side_effect=lambda ref: self.merge)
        self.api = self.patch(shadow, "api", side_effect=self.reply)
        self.proof = self.patch(shadow, "proof", return_value={"job_id": 80, "tree": TREE})

    def patch(self, target, name, **kwargs):
        patcher = patch.object(target, name, **kwargs)
        self.addCleanup(patcher.stop)
        return patcher.start()

    def reply(self, path):
        if path.startswith("branches/"):
            branch = unquote(path.split("/", 1)[1])
            return {"name": branch, "protected": True, "commit": {"sha": self.tips[branch]}}
        if path == "pulls?state=open&head=jasontfox%3Afeature%2Ftopic&per_page=100":
            return [deepcopy(self.pr)]
        if path == "pulls?state=all&head=jasontfox%3Afeature%2Ftopic&per_page=100":
            return deepcopy([self.pr, *self.other_pulls])
        if path == "actions/runs/10":
            return deepcopy(self.run)
        if path == "actions/runs/8":
            return deepcopy(self.old)
        if path.startswith(f"actions/workflows/{shadow.WORKFLOW_ID}/runs?per_page=20&"):
            return {"workflow_runs": self.history if "status=success" in path else self.recent}
        raise AssertionError(path)


class ShadowTests(ShadowFixture, unittest.TestCase):
    def test_completed_pr(self):
        self.assertEqual(shadow.completion(self.event), self.run)

    def test_wrong_actor_id_or_login(self):
        for field, key, value in (("actor", "id", 99), ("triggering_actor", "login", "other")):
            with self.subTest(field=field, key=key):
                with patch.dict(self.run, {field: {**self.run[field], key: value}}):
                    with self.assertRaisesRegex(ValueError, "run_actor"):
                        shadow.completion(self.event)

    def test_wrong_workflow_path(self):
        self.run["path"] = "other"
        with self.assertRaisesRegex(ValueError, "workflow"):
            shadow.completion(self.event)

    def test_unrelated_dispatch_and_legacy_push(self):
        for event in ("workflow_dispatch", "push"):
            with self.subTest(event=event):
                self.event["workflow_run"]["event"] = event
                with self.assertRaises(shadow.Ignored):
                    shadow.completion(self.event)
        self.api.assert_not_called()

    def test_stale_attempt(self):
        self.run["run_attempt"] += 1
        with self.assertRaisesRegex(shadow.Ignored, "superseded_attempt"):
            shadow.completion(self.event)

    def test_superseded_run(self):
        self.recent.append(dict(self.run, id=11))
        with self.assertRaisesRegex(shadow.Ignored, "superseded_completion"):
            shadow.completion(self.event)

    def test_pull_policy_needs_exact_acknowledgment(self):
        self.same_policy.return_value = False
        exact = f"CI policy reviewed: {HEAD}"
        for body in ("", f"CI policy reviewed: {MAIN}", f"{exact}\n{exact}"):
            with self.subTest(body=body):
                self.pr["body"] = body
                with self.assertRaisesRegex(ValueError, "policy_review"):
                    shadow.pull_target([self.pr], "main", HEAD, "feature/topic")
        self.pr["body"] = exact
        self.assertEqual(shadow.pull_target([self.pr], "main", HEAD, "feature/topic"),
                         (1, "feature/topic", MERGE, MAIN, HEAD, True))

    def test_source_requires_original_pr_proof(self):
        self.history[:0] = [
            dict(self.old, event="push", head_branch="develop", id=7, run_attempt=attempt)
            for attempt in (1, 2)
        ]
        for lane in ("26", "27"):
            with self.subTest(lane=lane):
                self.proof.reset_mock()
                source = shadow.source_match(lane, TREE, shadow.timestamp(WHEN), self.run)
                self.assertEqual(source, (self.old, {"job_id": 80, "tree": TREE}))
                self.proof.assert_called_once_with(self.old, lane)

    def test_unusable_source_loses_only_optimization(self):
        self.proof.side_effect = ValueError("private detail")
        self.assertIsNone(shadow.source_match("26", TREE, shadow.timestamp(WHEN), self.run))

    def test_source_at_cutoff_and_overlarge_history(self):
        self.old["updated_at"] = WHEN
        self.assertIsNone(shadow.source_match("26", TREE, shadow.timestamp(WHEN), self.run))
        self.history[:] = [self.old] * 21
        self.assertIsNone(shadow.source_match("26", TREE, shadow.timestamp(WHEN), self.run))
        self.proof.assert_not_called()


if __name__ == "__main__":
    unittest.main()
