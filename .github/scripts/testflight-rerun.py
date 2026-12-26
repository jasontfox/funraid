"""Block delivery unless dispatch history proves no possible prior upload."""

import os
import re
import sys

from ci_shadow import DATA_ERRORS, REPOSITORY, WORKFLOW_ID, WORKFLOW_PATH, branch_tip, repository
from shadow_proof import api
from verify_evidence import git_id, match, positive, require


UPLOAD_JOB = "Upload internal TestFlight build"
CONFIRM_JOB = "Confirm internal TestFlight build"
UPLOAD_STEP = "Upload to App Store Connect"
JOBS = {
    "Select simulator coverage", "Verify simulator coverage",
    "iOS simulator tests", "Integrated iOS 26 simulator tests",
    UPLOAD_JOB, CONFIRM_JOB,
}
CONCLUSIONS = {
    "action_required", "cancelled", "failure", "neutral",
    "skipped", "stale", "success", "timed_out",
}


def skipped(job):
    runner = job["runner_id"]
    return (
        job["conclusion"] == "skipped"
        and (runner is None or (type(runner) is int and runner == 0))
        and job["steps"] == []
    )


def complete_list(record, field):
    entries = record[field]
    require(type(entries) is list and 0 < len(entries) <= 100, "history_incomplete")
    match(record, {"total_count": len(entries)}, "history_count")
    return entries


def check_attempt(run_id, head_sha, attempt):
    history = api(f"actions/runs/{run_id}/attempts/{attempt}/jobs?per_page=100")
    jobs = {}
    ids = set()
    for job in complete_list(history, "jobs"):
        match(job, {
            "run_id": run_id, "run_attempt": attempt, "head_sha": head_sha,
            "status": "completed",
        }, "history_job_identity")
        name, job_id = job["name"], job["id"]
        require(name in JOBS and name not in jobs and positive(job_id) and job_id not in ids,
                "history_job_duplicate_or_unknown")
        require(job["conclusion"] in CONCLUSIONS and type(job["steps"]) is list,
                "history_job_result")
        runner = job["runner_id"]
        require(runner is None or (type(runner) is int and runner >= 0), "history_job_runner")
        jobs[name] = job
        ids.add(job_id)

    require(jobs.keys() == JOBS, "history_jobs_incomplete")
    require(skipped(jobs[CONFIRM_JOB]), "history_confirmation_may_have_run")
    upload = jobs[UPLOAD_JOB]
    if skipped(upload):
        return

    require(upload["conclusion"] in {"failure", "cancelled"}, "history_upload_may_have_run")
    upload_steps = []
    for step in upload["steps"]:
        match(step, {"status": "completed"}, "history_step_incomplete")
        require(type(step["name"]) is str and bool(step["name"]), "history_step_name")
        require(step["conclusion"] in CONCLUSIONS, "history_step_result")
        if step["name"] == UPLOAD_STEP:
            upload_steps.append(step)
    require(len(upload_steps) == 1, "history_upload_step_incomplete")
    match(upload_steps[0], {"status": "completed", "conclusion": "skipped"},
          "history_upload_may_have_run")


def dispatch_history(head_sha, run_id, attempt):
    query = f"per_page=100&event=workflow_dispatch&head_sha={head_sha}"
    records = api(f"actions/workflows/{WORKFLOW_ID}/runs?{query}")
    runs = {}
    for run in complete_list(records, "workflow_runs"):
        match(run, {
            "workflow_id": WORKFLOW_ID, "path": WORKFLOW_PATH,
            "event": "workflow_dispatch", "head_sha": head_sha, "head_branch": "main",
        }, "history_run_identity")
        repository(run["repository"])
        repository(run["head_repository"])
        identifier, latest = run["id"], run["run_attempt"]
        require(positive(identifier) and positive(latest) and identifier not in runs,
                "history_run_duplicate_or_invalid")
        if identifier == run_id:
            match(run, {
                "run_attempt": attempt, "status": "in_progress",
                "conclusion": None,
            }, "history_current_run")
        else:
            require(run["status"] == "completed" and run["conclusion"] in CONCLUSIONS,
                    "history_other_run_not_complete")
        runs[identifier] = (latest, run["status"], run["conclusion"])
    require(run_id in runs, "history_current_run_missing")
    return runs


def check_history(env):
    match(env, {
        "GITHUB_REPOSITORY": REPOSITORY, "GITHUB_REF": "refs/heads/main",
        "GITHUB_REF_PROTECTED": "true",
        "GITHUB_WORKFLOW_REF": f"{REPOSITORY}/{WORKFLOW_PATH}@refs/heads/main",
        "GITHUB_EVENT_NAME": "workflow_dispatch",
    }, "history_environment")
    head_sha = env["GITHUB_SHA"]
    match(env, {"GITHUB_WORKFLOW_SHA": head_sha}, "history_workflow_revision")
    run_id, attempt = (env[key] for key in ("GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT"))
    require(git_id(head_sha) and all(re.fullmatch(r"[1-9][0-9]{0,18}", value)
                                    for value in (run_id, attempt)), "history_current_identity")
    run_id, attempt = int(run_id), int(attempt)
    require(branch_tip("main") == head_sha, "history_main_tip")
    runs = dispatch_history(head_sha, run_id, attempt)
    for identifier, (latest, _, _) in runs.items():
        prior_attempts = attempt - 1 if identifier == run_id else latest
        for previous in range(1, prior_attempts + 1):
            check_attempt(identifier, head_sha, previous)
    require(dispatch_history(head_sha, run_id, attempt) == runs, "history_changed")
    require(branch_tip("main") == head_sha, "history_main_tip")


def main():
    try:
        check_history(dict(os.environ))
    except DATA_ERRORS:
        sys.exit("::error::TestFlight delivery blocked by incomplete or unsafe dispatch history.")
    print("Verified that no prior dispatch attempt could have reached TestFlight upload.")


if __name__ == "__main__":
    main()
