"""Exercise protected status attribution and publication without API writes."""

import json
import unittest
from unittest.mock import patch

import publisher
from test_evidence_shadow import BASE, HEAD, MAIN, MERGE, NEXT_MERGE, OLD_HEAD, WHEN, ShadowFixture


class PublisherTests(ShadowFixture, unittest.TestCase):
    def setUp(self):
        super().setUp()
        self.git.side_effect = self.git_record
        self.blobs = {}
        self.lines = ["- Verified coverage"]
        self.gate = self.patch(publisher.ci_gate, "observe", return_value=self.lines)
        self.transport = self.patch(publisher, "_read", side_effect=self.status_response)
        self.selector = {
            "id": 100, "name": publisher.ci_gate.SELECT, "run_id": 10,
            "run_attempt": 1, "head_sha": HEAD, "status": "completed",
            "started_at": WHEN, "completed_at": WHEN,
            "steps": [{"name": publisher.CHECKOUT, **publisher.SUCCESS,
                       "started_at": WHEN, "completed_at": WHEN}],
        }
        self.log = self.patch(publisher, "_download", return_value=self.checkout_log(MERGE))

    def reply(self, path):
        if path == "actions/runs/10/attempts/1/jobs?per_page=100":
            return {"total_count": 1, "jobs": [self.selector]}
        return super().reply(path)

    def checkout_log(self, commit):
        return f"{WHEN} [command]/usr/bin/git log -1 --format=%H\n{WHEN} {commit}\n".encode()

    def git_record(self, action, *args):
        if action == "rev-parse":
            return MAIN.encode()
        self.assertEqual((action, args[0], args[2:]),
                         ("ls-tree", "-z", ("--", publisher.shadow.WORKFLOW_PATH)))
        return self.blobs.get(args[1], self.blob())

    def blob(self, mode="100644", oid=MAIN):
        return f"{mode} blob {oid}\t{publisher.shadow.WORKFLOW_PATH}\x00".encode()

    def status_response(self, command, limit):
        self.assertEqual(command[:6], [
            "gh", "api", "--hostname", "github.com", "--method", "POST",
        ])
        self.assertEqual(command[6], f"repos/{publisher.shadow.REPOSITORY}/statuses/{HEAD}")
        self.assertEqual(command[7::2], ["--raw-field"] * 4)
        fields = dict(arg.split("=", 1) for arg in command[8::2])
        self.assertEqual(fields["context"], "Funraid / protected simulator")
        self.assertEqual(fields["target_url"], f"{publisher.shadow.LINK}/90")
        return json.dumps({"id": 100, **fields}).encode()

    def publish(self):
        return publisher.publish(self.event, self.env)

    def assert_status(self, state, description):
        self.transport.assert_called_once()
        fields = self.transport.call_args.args[0]
        self.assertIn(f"state={state}", fields)
        self.assertIn(f"description={description}", fields)

    def test_publish_success(self):
        self.assertEqual(self.publish(), (0, self.lines))
        self.gate.assert_called_once_with(self.run, sources=[])
        self.assert_status("success", "Simulator coverage verified")

    def test_rejected_evidence_publishes_failure(self):
        self.gate.side_effect = ValueError("private proof data")
        self.assertEqual(self.publish(), (1, ["- Simulator coverage rejected"]))
        self.assert_status("failure", "Simulator coverage rejected")

    def test_unsuccessful_current_run_publishes_failure(self):
        self.run["conclusion"] = self.event["workflow_run"]["conclusion"] = "cancelled"
        self.assertEqual(self.publish()[0], 1)
        self.assert_status("failure", "Simulator coverage rejected")
        self.gate.assert_not_called()

    def test_superseded_attempt_is_ignored(self):
        self.run["run_attempt"] += 1
        self.assertEqual(self.publish()[0], 0)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_actor_mismatch_fork_and_supplied_association_are_unattributable(self):
        for key, value in (
            ("triggering_actor", {"login": publisher.shadow.OWNER, "id": 3}),
            ("head_repository", {**self.repo, "id": 2}),
            ("pull_requests", [{"number": 2}]),
        ):
            with self.subTest(field=key), patch.dict(self.run, {key: value}):
                self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_event_association_must_agree_with_live_pr(self):
        self.event["workflow_run"]["pull_requests"] = [{"number": 2}]
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_unprotected_workflow_identity_blocks_publication(self):
        for key, value in (
            ("GITHUB_WORKFLOW_SHA", OLD_HEAD),
            ("GITHUB_WORKFLOW_REF", self.env["GITHUB_WORKFLOW_REF"].replace("main", "develop")),
        ):
            with self.subTest(field=key), patch.dict(self.env, {key: value}):
                self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_delayed_completion_cannot_attach_to_new_pull_on_same_head(self):
        self.pr["created_at"] = "2026-12-25T10:01:00Z"
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_unassociated_run_with_overlapping_same_head_pull_is_ambiguous(self):
        self.other_pulls.append(dict(self.pr, number=2, state="closed", closed_at=WHEN))
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_unassociated_run_can_use_history_with_no_overlapping_pull(self):
        self.other_pulls.append(dict(self.pr, number=2, state="closed",
                                     closed_at="2026-12-25T09:59:59Z"))
        self.assertEqual(self.publish(), (0, self.lines))
        self.assert_status("success", "Simulator coverage verified")

    def test_unassociated_run_requires_a_complete_history_page(self):
        self.other_pulls.extend(dict(self.pr, number=number) for number in range(2, 101))
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_explicit_association_does_not_require_history(self):
        self.run["pull_requests"] = [{"number": 1}]
        self.other_pulls.append(dict(self.pr, number=2, state="closed", closed_at=WHEN))
        self.assertEqual(self.publish(), (0, self.lines))
        self.assert_status("success", "Simulator coverage verified")

    def test_reused_source_supersession_blocks_success(self):
        def verify(_, *, sources):
            sources.append(dict(self.old))
            self.old["run_attempt"] += 1
            return self.lines

        self.gate.side_effect = verify
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()

    def test_retargeted_run_checkout_cannot_attach_to_main_pr(self):
        self.log.return_value = self.checkout_log(BASE)
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_missing_selector_log_prevents_publication(self):
        self.log.side_effect = ValueError("missing log")
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.gate.assert_not_called()

    def test_failed_run_with_selector_checkout_movement_does_not_publish(self):
        def verify(_, *, sources):
            self.merge = NEXT_MERGE
            raise ValueError("proof rejected")

        self.gate.side_effect = verify
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()

    def test_invalid_selector_checkout_prevents_publication(self):
        for record, fields in ((self.selector, {"run_attempt": 2}),
                               (self.selector["steps"][0], {"conclusion": "failure"})):
            with self.subTest(fields=fields), patch.dict(record, fields):
                self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()
        self.log.assert_not_called()

    def test_duplicate_acknowledgment_publishes_failure(self):
        self.blobs[self.merge] = self.blob(oid=HEAD)
        self.same_policy.return_value = False
        line = f"CI policy reviewed: {HEAD}"
        self.pr["body"] = f"{line}\n{line}"
        self.assertEqual(self.publish()[0], 1)
        self.assert_status("failure", "Simulator coverage rejected")
        self.gate.assert_not_called()

    def test_changed_workflow_with_acknowledgment_calls_independent_gate(self):
        self.blobs[self.merge] = self.blob(oid=HEAD)
        self.same_policy.return_value = False
        self.pr["body"] = f"CI policy reviewed: {HEAD}"
        self.assertEqual(self.publish(), (0, self.lines))
        self.gate.assert_called_once_with(self.run, sources=[])
        self.assert_status("success", "Simulator coverage verified")

    def test_acknowledgment_drift_with_unchanged_workflow_blocks_success(self):
        self.same_policy.return_value = False
        self.pr["body"] = f"CI policy reviewed: {HEAD}"

        def verify(_, *, sources):
            self.pr["body"] = ""
            return self.lines

        self.gate.side_effect = verify
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()

    def test_base_or_head_movement_blocks_success(self):
        for branch in ("main", "feature/topic"):
            with self.subTest(branch=branch), patch.dict(self.tips):
                def verify(_, *, sources):
                    self.tips[branch] = OLD_HEAD
                    return self.lines

                self.gate.side_effect = verify
                self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()

    def test_merge_movement_blocks_success(self):
        def verify(_, *, sources):
            self.merge = NEXT_MERGE
            return self.lines

        self.gate.side_effect = verify
        self.assertEqual(self.publish()[0], 1)
        self.transport.assert_not_called()

    def test_supersession_during_verification_blocks_publication(self):
        def verify(_, *, sources):
            self.recent.append(dict(self.run, id=11))
            return self.lines

        self.gate.side_effect = verify
        self.assertEqual(self.publish()[0], 0)
        self.transport.assert_not_called()

    def test_wrong_parents_publish_failure(self):
        self.run["pull_requests"] = [{"number": 1}]
        self.parents.side_effect = lambda _: [self.merge, HEAD, MAIN]
        self.assertEqual(self.publish()[0], 1)
        self.assert_status("failure", "Simulator coverage rejected")
        self.gate.assert_not_called()

    def test_invalid_candidate_workflow_blob_publishes_failure(self):
        for entry in (self.blob(mode="120000"), b"", self.blob() * 2):
            with self.subTest(entry=entry):
                self.transport.reset_mock()
                self.blobs[self.merge] = entry
                self.assertEqual(self.publish()[0], 1)
                self.assert_status("failure", "Simulator coverage rejected")
        self.gate.assert_not_called()

    def test_failed_api_write_is_sanitized(self):
        self.transport.side_effect = ValueError("private API response")
        self.assertEqual(self.publish(), (1, ["- Unable to publish protected simulator status"]))

    def test_status_response_must_confirm_every_field(self):
        for key, value in (("id", 0), ("id", True), ("description", "other"),
                           ("state", "failure"), ("context", "other"), ("target_url", "other")):
            with self.subTest(key=key):
                def reply(*args):
                    record = json.loads(self.status_response(*args))
                    record[key] = value
                    return json.dumps(record).encode()

                self.transport.side_effect = reply
                self.assertEqual(self.publish(), (1, ["- Unable to publish protected simulator status"]))


if __name__ == "__main__":
    unittest.main()
