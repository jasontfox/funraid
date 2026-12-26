"""Offline dispatch and rehearsal verification fixtures."""

from datetime import timedelta
import hashlib
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import delivery
from test_evidence_verifier import BASE, HEAD, NOW, time_at, zip_bytes
import verify_evidence as verifier


IDENTITY = {
    "commit": HEAD, "version": "0.25.1", "source_run": "", "tag_object": BASE,
    "tree": "c" * 40, "policy_sha256": "d" * 64, "notes_sha256": "e" * 64,
}


def dispatch(run_id=123, attempt=2):
    repo = {"id": 1485204703, "full_name": "jasontfox/funraid",
            "owner": {"id": 4161622, "login": "jasontfox"}}
    return {**verifier.SUCCESS, "id": run_id, "run_attempt": attempt, "head_sha": HEAD,
            "head_branch": "main", "event": "workflow_dispatch", "workflow_id": 456963401,
            "path": ".github/workflows/internal-testflight.yml", "actor": {"login": "jasontfox", "id": 4161622},
            "triggering_actor": {"login": "jasontfox", "id": 4161622}, "repository": repo, "head_repository": repo,
            "created_at": time_at(0), "updated_at": time_at(300), "run_number": 80}


class InputsTests(unittest.TestCase):
    def test_strict_inputs_match_event(self):
        with TemporaryDirectory() as temporary:
            path = Path(temporary) / "event.json"
            raw = {"commit": HEAD, "version": "0.25.1", "dry_run": "true"}
            env = {key.upper(): value for key, value in raw.items()}
            env.update(GITHUB_EVENT_PATH=str(path), DRY_RUN_ID="", SOURCE_RUN="")
            path.write_text(json.dumps({"inputs": raw}), encoding="utf-8")
            self.assertEqual(delivery.inputs(env), {**raw, "dry_run_id": "", "source_run": ""})
            for key, value in [("COMMIT", HEAD.upper()), ("VERSION", "0.025.1"),
                               ("DRY_RUN", "True"), ("DRY_RUN_ID", "12"), ("SOURCE_RUN", "01"),
                               ("SOURCE_RUN", "1" * 20), ("VERSION", "0.25.2")]:
                with self.subTest(key=key, value=value), self.assertRaises(ValueError):
                    delivery.inputs({**env, key: value})
            path.write_text(json.dumps({"inputs": {**raw, "dry_run": True}}), encoding="utf-8")
            with self.assertRaises(ValueError):
                delivery.inputs(env)

    def test_notes_limits_and_line_endings(self):
        self.assertEqual(delivery.notes_text(b" Notes \n\n"), " Notes \n")
        for raw in (b"\n", b"a\r\n", b"a\tb", b"a\x00", b"\xff", b"a" * 4001,
                    ("é" * 16001).encode(), "one\u2028two".encode()):
            with self.subTest(size=len(raw)), self.assertRaises(ValueError):
                delivery.notes_text(raw)


class TargetTests(unittest.TestCase):
    def test_exact_local_git_objects_and_remote_tag_agree(self):
        with TemporaryDirectory() as temporary:
            root = Path(temporary)

            def git(*args):
                return subprocess.check_output(
                    ["git", "-c", "user.name=Synthetic", "-c", "user.email=synthetic@example.invalid",
                     "-c", "commit.gpgsign=false", "-c", "tag.gpgsign=false", *args],
                    cwd=root, stderr=subprocess.PIPE, text=True,
                ).strip()

            def put(path, text):
                file = root / path
                file.parent.mkdir(parents=True, exist_ok=True)
                file.write_text(text, encoding="utf-8")

            git("init")
            project = delivery.evidence.PROJECT.decode("ascii")
            put(project, "\tMARKETING_VERSION = 0.25.0;\n\tCURRENT_PROJECT_VERSION = 1033;\n" * 2)
            put(delivery.shadow.WORKFLOW_PATH, "Synthetic reviewed workflow\n")
            git("add", ".")
            git("commit", "-m", "Reviewed main")
            main = git("rev-parse", "HEAD")
            put(project, "\tMARKETING_VERSION = 0.25.1;\n\tCURRENT_PROJECT_VERSION = 1033;\n" * 2)
            notes = "Verify the System Log.\n"
            put("release-notes/0.25.1.md", notes)
            git("add", ".")
            git("commit", "-m", "Release commit")
            commit = git("rev-parse", "HEAD")
            git("tag", "-a", "v0.25.1", "-m", "Release")
            tag = git("rev-parse", "refs/tags/v0.25.1")
            reference = {"ref": "refs/tags/v0.25.1", "object": {"type": "tag", "sha": tag}}
            annotated = {"sha": tag, "tag": "v0.25.1", "object": {"type": "commit", "sha": commit}}
            api = {"git/ref/tags/v0.25.1": reference, f"git/tags/{tag}": annotated}
            env = {"GITHUB_REF": delivery.REF, "GITHUB_REF_PROTECTED": "true",
                   "GITHUB_WORKFLOW_REF": f"jasontfox/funraid/{delivery.shadow.WORKFLOW_PATH}@{delivery.REF}",
                   "GITHUB_WORKFLOW_SHA": commit, "GITHUB_SHA": commit}
            supplied = {"commit": commit, "version": "0.25.1", "source_run": ""}
            run = {**dispatch(), "head_sha": commit}
            with patch.object(delivery.evidence, "ROOT", root), \
                    patch.object(delivery.shadow, "branch_tip", return_value=commit) as tip, \
                    patch.object(delivery.acquisition, "api", side_effect=api.__getitem__):
                actual_main, identity = delivery.target(run, supplied, env)
                self.assertEqual((actual_main, identity["tag_object"], identity["tree"]),
                                 (commit, tag, git("rev-parse", "HEAD^{tree}")))
                self.assertEqual(identity["notes_sha256"], hashlib.sha256(notes.encode()).hexdigest())
                for changes in [
                    {"GITHUB_REF": "refs/heads/develop"},
                    {"GITHUB_REF_PROTECTED": "false"},
                    {"GITHUB_WORKFLOW_REF": env["GITHUB_WORKFLOW_REF"].replace("/main", "/develop")},
                    {"GITHUB_WORKFLOW_SHA": main},
                ]:
                    with self.subTest(changes=changes), self.assertRaisesRegex(ValueError, "dispatch_ref"):
                        delivery.target(run, supplied, {**env, **changes})
                with patch.dict(run, head_branch="develop"), self.assertRaisesRegex(ValueError, "dispatch_run"):
                    delivery.target(run, supplied, env)
                tip.return_value = main
                with self.assertRaisesRegex(ValueError, "main_tip"):
                    delivery.target(run, supplied, env)
                tip.return_value = commit
                with patch.dict(reference["object"], type="commit", sha=commit):
                    with self.assertRaisesRegex(ValueError, "annotated_tag"):
                        delivery.target(run, supplied, env)
                with patch.dict(annotated["object"], type="tag", sha=tag):
                    with self.assertRaisesRegex(ValueError, "direct_tag_target"):
                        delivery.target(run, supplied, env)
                with patch.dict(annotated["object"], sha=main):
                    with self.assertRaisesRegex(ValueError, "direct_tag_target"):
                        delivery.target(run, supplied, env)
                git("tag", "-f", "v0.25.1", commit)
                with self.assertRaisesRegex(ValueError, "local_tag"):
                    delivery.target(run, supplied, env)
                git("tag", "-f", "-a", "v0.25.1", main, "-m", "Stale release")
                with self.assertRaisesRegex(ValueError, "local_tag"):
                    delivery.target(run, supplied, env)


class RehearsalArchiveTests(unittest.TestCase):
    def setUp(self):
        self.run = dispatch()
        self.job = {"id": 500, "started_at": time_at(20), "completed_at": time_at(200),
                    "steps": [{**verifier.SUCCESS, "name": delivery.UPLOAD_STEP,
                               "started_at": time_at(150), "completed_at": time_at(190)}]}
        self.payload = delivery.record_fields(self.run, IDENTITY)
        self.payload.update(lane26="123.2.501", lane27="71.1.502")
        self.set_archive([("dry.json", json.dumps(self.payload))])

    def set_archive(self, entries):
        self.archive = zip_bytes(entries)
        digest = hashlib.sha256(self.archive).hexdigest()
        size = len(self.archive)
        self.artifact = {
            "id": 701, "name": "dry-proof-2", "size_in_bytes": size, "expired": False,
            "created_at": time_at(163), "expires_at": time_at(8 * 86400), "digest": "sha256:" + digest,
            "workflow_run": {"id": self.run["id"], "repository_id": 1485204703,
                             "head_repository_id": 1485204703, "head_sha": HEAD},
        }
        self.log = "\n".join([
            f"{time_at(150)} ##[group]{delivery.UPLOAD_ACTION}",
            f"{time_at(164)} SHA256 digest of uploaded artifact zip is {digest}",
            f"{time_at(170)} Artifact dry-proof-2 has been successfully uploaded! "
            f"Final size is {size} bytes. Artifact ID is 701",
        ]).encode()

    def read(self, now=NOW, extra=()):
        def download(path, limit):
            if path == "actions/jobs/500/logs":
                self.assertEqual(limit, 8 * verifier.MIB)
                return self.log
            self.assertEqual((path, limit), ("actions/artifacts/701/zip", verifier.MIB))
            return self.archive

        artifacts = [self.artifact, *extra]
        with patch.object(delivery.acquisition, "api",
                          return_value={"total_count": len(artifacts), "artifacts": artifacts}), \
                patch.object(delivery.acquisition, "_download", side_effect=download):
            return delivery.rehearsal_record(self.run, self.job, now)

    def test_reads_exact_artifact(self):
        self.assertEqual(self.read(), self.payload)

    def test_rejects_expired_even_with_future_github_expiry(self):
        cutoff = verifier.timestamp(self.artifact["created_at"]) + timedelta(days=7)
        with self.assertRaises(ValueError):
            self.read(cutoff)
        self.artifact["expired"] = True
        with self.assertRaises(ValueError):
            self.read()
        self.artifact["expired"] = False
        self.artifact["expires_at"] = time_at(600)
        with self.assertRaises(ValueError):
            self.read()

    def test_rejects_wrong_step_duplicate_and_wrong_archive_members(self):
        with self.assertRaises(ValueError):
            self.read(extra=(dict(self.artifact, id=702),))
        self.job["steps"][0]["name"] = "An unrelated step"
        with self.assertRaises(ValueError):
            self.read()
        self.job["steps"][0]["name"] = delivery.UPLOAD_STEP
        self.set_archive([("dry.json", "{}"), ("extra", "{}")])
        with self.assertRaises(ValueError):
            self.read()
        self.set_archive([("dry.json", '{"schema":1,"schema":1}')])
        with self.assertRaises(ValueError):
            self.read()

    def test_dry_select_and_gate_then_live_select_gate_and_guard(self):
        dry = {**self.run, **delivery.gate.ACTIVE}
        live = {**dispatch(124), **delivery.gate.ACTIVE, "created_at": time_at(400),
                "updated_at": time_at(500)}
        current = dry

        def job(run, name, job_id, **changes):
            return {**verifier.SUCCESS, "name": name, "id": job_id, "run_id": run["id"],
                    "run_attempt": run["run_attempt"], "head_sha": HEAD, **changes}

        def skipped_job(run, name, job_id):
            return job(run, name, job_id, conclusion="skipped", runner_id=None, steps=[])

        original_jobs = [
            job(dry, delivery.gate.SELECT, 499),
            job(dry, verifier.JOB_NAMES["26"], 501),
            job(dry, verifier.JOB_NAMES["27"], 502),
            job(dry, delivery.gate.GATE, 500, **{key: value for key, value in self.job.items()
                                               if key != "id"}),
            *(skipped_job(dry, name, 503 + index)
              for index, name in enumerate(delivery.ENVIRONMENT_JOBS)),
        ]
        live_jobs = [
            job(live, delivery.gate.SELECT, 599),
            skipped_job(live, verifier.JOB_NAMES["26"], 601),
            skipped_job(live, verifier.JOB_NAMES["27"], 602),
            job(live, delivery.gate.GATE, 600),
        ]

        def api(path):
            runs = {f"actions/runs/{current['id']}": current}
            if current is live:
                runs[f"actions/runs/{dry['id']}"] = self.run
            if path in runs:
                return runs[path]
            if path.endswith("/jobs?per_page=100"):
                if path == "actions/runs/123/attempts/2/jobs?per_page=100":
                    records = original_jobs[:3] if current is dry else original_jobs
                else:
                    self.assertEqual(path, "actions/runs/124/attempts/2/jobs?per_page=100")
                    records = live_jobs
                return {"total_count": len(records), "jobs": records}
            self.assertEqual(path, "actions/runs/123/artifacts?per_page=100")
            return {"total_count": 1, "artifacts": [self.artifact]}

        def download(path, _limit):
            if path == "actions/jobs/500/logs":
                return self.log
            self.assertEqual(path, "actions/artifacts/701/zip")
            return self.archive

        def prove(run, lane, commit, base=None, head=None, *, current=None):
            self.assertEqual((run["id"], commit, base, head), (123, HEAD, None, None))
            self.assertEqual(current, (123, 2) if run["status"] == "in_progress" else None)
            return {"commit": HEAD, "tree": IDENTITY["tree"],
                    "job_id": {"26": 501, "27": 502}[lane]}

        def env_for(directory, run, dry_run, dry_id):
            event = directory / "event.json"
            supplied = {"commit": HEAD, "version": IDENTITY["version"],
                        "dry_run": dry_run, "dry_run_id": dry_id, "source_run": ""}
            event.write_text(json.dumps({"inputs": supplied}), encoding="utf-8")
            return {
                **{key.upper(): value for key, value in supplied.items()},
                "GITHUB_EVENT_PATH": str(event), "GITHUB_OUTPUT": str(directory / "output"),
                "RUNNER_TEMP": str(directory), "GITHUB_RUN_ID": str(run["id"]),
                "GITHUB_RUN_ATTEMPT": str(run["run_attempt"]), "GITHUB_RUN_NUMBER": "80",
                "GITHUB_EVENT_NAME": delivery.DISPATCH, "GITHUB_REPOSITORY": delivery.shadow.REPOSITORY,
                "UPLOAD_ENABLED": "true",
            }

        with TemporaryDirectory() as temporary, \
                patch.object(delivery, "target", return_value=(HEAD, IDENTITY)), \
                patch.object(delivery.shadow, "api", side_effect=api), \
                patch.object(delivery.acquisition, "api", side_effect=api), \
                patch.object(delivery.acquisition, "_download", side_effect=download), \
                patch.object(delivery.acquisition, "proof", side_effect=prove), \
                patch.object(delivery.gate, "proof", side_effect=prove), \
                patch.object(delivery.gate, "history", return_value=[]), \
                patch.object(delivery, "datetime") as clock:
            clock.now.return_value = NOW
            directory = Path(temporary)
            dry_env = env_for(directory, dry, "true", "")
            output = directory / "output"
            delivery.execute("select", dry_env)
            self.assertEqual(output.read_text(), "lane26=fresh\nlane27=fresh\n")
            lines = delivery.execute("gate", {**dry_env, "LANE26": "fresh", "LANE27": "fresh"})
            self.assertIn("Rehearsal ID 123", lines[0])
            record = (directory / "dry.json").read_bytes()
            self.assertEqual(json.loads(record), {**delivery.record_fields(dry, IDENTITY),
                                                  "lane26": "123.2.501", "lane27": "123.2.502"})
            self.set_archive([("dry.json", record)])
            output.unlink()

            current = live
            live_env = env_for(directory, live, "false", "123")
            delivery.execute("select", live_env)
            self.assertEqual(output.read_text(), "lane26=123.2.501\nlane27=123.2.502\n")
            live_env.update(LANE26="123.2.501", LANE27="123.2.502")
            delivery.execute("gate", live_env)
            lines = delivery.execute("guard", live_env)
            self.assertIn("build 1080", lines[-1])
            self.assertEqual(delivery.execute("confirm", live_env),
                             ["- Verified delivery target for TestFlight confirmation"])
            with self.assertRaisesRegex(ValueError, "confirmation_mode"):
                delivery.execute("confirm", env_for(directory, live, "true", ""))


class DeliveryProofTests(unittest.TestCase):
    def setUp(self):
        self.dry = dispatch()
        self.live = {**dispatch(124), "created_at": time_at(400)}
        self.prior = {**dispatch(71, 1), "event": "pull_request", "head_branch": "feature/source", "created_at": time_at(-600),
                      "updated_at": time_at(-1)}
        self.request = {"dry_run_id": "123", "source_run": ""}
        self.record = {**delivery.record_fields(self.dry, IDENTITY),
                       "lane26": "123.2.501", "lane27": "71.1.502"}
        self.jobs = {
            delivery.gate.GATE: {"id": 500},
            verifier.JOB_NAMES["26"]: {"id": 501, **verifier.SUCCESS},
            verifier.JOB_NAMES["27"]: {"id": 503, "status": "completed", "conclusion": "skipped",
                                       "runner_id": None, "steps": []},
        }

    def verify(self):
        def load(run_id):
            return {123: self.dry, 71: self.prior}[run_id]

        def prove(run, lane, *commit):
            if run["id"] == 123:
                self.assertEqual((lane, commit), ("26", (HEAD,)))
                job_id = 501
            else:
                self.assertEqual((lane, commit), ("27", ()))
                job_id = 502
            return {"commit": HEAD, "job_id": job_id, "tree": IDENTITY["tree"]}

        with patch.object(delivery, "by_id", side_effect=load), \
                patch.object(delivery, "rehearsal_jobs", return_value=self.jobs), \
                patch.object(delivery, "rehearsal_record", return_value=self.record), \
                patch.object(delivery.acquisition, "proof", side_effect=prove), \
                patch.object(delivery.shadow, "refresh_run"):
            return delivery.rehearsal(self.live, self.request, IDENTITY)

    def test_rechecks_original_dry_and_prior_run(self):
        decisions, proofs = self.verify()
        self.assertEqual(decisions, {"26": "123.2.501", "27": "71.1.502"})
        self.assertEqual([proofs[lane][0]["id"] for lane in delivery.gate.LANES], [123, 71])

    def test_rejects_record_changes_and_malformed_references(self):
        for change in ({"notes_sha256": "f" * 64}, {"tag_object": HEAD}, {"source_run": "71"},
                       {"lane27": "71.2.502"}, {"lane27": "71.1.503"}, {"dry_run": 1},
                       {"attempt": True}, {"unknown": None}, {"lane26": "123.2.801"}):
            with self.subTest(change=change), patch.dict(self.record, change):
                with self.assertRaises(ValueError):
                    self.verify()

    def test_rejects_historical_rehearsal_from_develop(self):
        with patch.dict(self.dry, head_branch="develop"), self.assertRaisesRegex(ValueError, "dispatch_run"):
            self.verify()

    def test_rejects_changed_attempt_or_executed_reused_lane(self):
        with patch.dict(self.dry, run_attempt=3):
            with self.assertRaises(ValueError):
                self.verify()
        self.jobs[verifier.JOB_NAMES["27"]]["runner_id"] = 12
        with self.assertRaises(ValueError):
            self.verify()

    def test_explicit_source_must_match_both_lanes_and_tree(self):
        request = {"source_run": "71"}
        good = {"tree": IDENTITY["tree"], "job_id": 502}
        with patch.object(delivery, "by_id", return_value=self.prior) as load, \
                patch.object(delivery.shadow, "refresh_run"), \
                patch.object(delivery.acquisition, "proof", side_effect=[good, good]):
            decisions, _ = delivery.dry_select(self.live, request, IDENTITY["tree"])
        self.assertEqual(decisions, {"26": "71.1.502", "27": "71.1.502"})
        load.assert_called_once_with(71)
        with patch.object(delivery, "by_id", return_value=self.prior), \
                patch.object(delivery.acquisition, "proof", side_effect=[good, {**good, "tree": BASE}]):
            with self.assertRaisesRegex(ValueError, "source_tree"):
                delivery.dry_select(self.live, request, IDENTITY["tree"])

    def test_guard_requires_live_switch_build_floor_and_successful_gate(self):
        request = {"dry_run": "false"}
        env = {"UPLOAD_ENABLED": "true", "GITHUB_RUN_NUMBER": "80",
               "LANE26": self.record["lane26"], "LANE27": self.record["lane27"]}
        decisions = {"26": env["LANE26"], "27": env["LANE27"]}
        with patch.object(delivery, "inputs", return_value=request), \
                patch.object(delivery.gate, "active", return_value=self.live), \
                patch.object(delivery, "target", return_value=(HEAD, IDENTITY)), \
                patch.object(delivery.gate, "jobs", side_effect=ValueError("gate_failed")) as jobs, \
                patch.object(delivery, "rehearsal", return_value=(decisions, {})):
            with self.assertRaisesRegex(ValueError, "gate_failed"):
                delivery.execute("guard", env)
            jobs.assert_called_once_with(self.live, completed=True)
            with self.assertRaisesRegex(ValueError, "upload_disabled"):
                delivery.execute("guard", {**env, "UPLOAD_ENABLED": "false"})
            for run_number in (34, 79):
                with self.subTest(run_number=run_number), patch.dict(self.live, run_number=run_number):
                    with self.assertRaisesRegex(ValueError, "build_floor"):
                        delivery.execute("guard", {**env, "GITHUB_RUN_NUMBER": str(run_number)})
            with patch.dict(request, dry_run="true"):
                with self.assertRaisesRegex(ValueError, "upload_disabled"):
                    delivery.execute("guard", env)


if __name__ == "__main__":
    unittest.main()
