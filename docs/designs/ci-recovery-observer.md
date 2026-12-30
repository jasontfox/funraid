# Observe simulator recovery on ordinary pull requests

## Problem statement

PR #137 lost a different hosted Mac on each of two attempts. A second run could reduce duplicate Mac starts only if a trusted reader can still verify the first job and attribute the new run to an owner reopening the same PR. The offline verifier proved neither property on GitHub. PR #139 also waited about ten minutes for iOS 27 before it started. Queue time alone cannot establish nonassignment.

## Goals and non-goals

Measure what the protected workflow token can actually read. Compare the next six ordinary PRs after this lands and extend observation until a qualifying miss and uniquely attributable reopen occur. Record sampling gaps and elapsed verification time. Never schedule work, change a status, transfer evidence to new storage or approve a merge. Leave full retries and delivery unchanged.

Count each distinct, naturally occurring same-repository PR to main with unchanged policy that requests simulator work once, in first request order. Exclude probes, prose exemptions and reruns from the six. Record failures and missing observations. Count one start per assigned simulator job with a positive runner ID. Measure queue time from job creation to recorded start and protected latency from candidate run creation to the matching status creation. Keep unassigned waits separate. For each invocation measure elapsed monotonic time from before the first GitHub read through the final verdict, including any reread.

## Proposed architecture

Run a separate Linux job in the protected publisher workflow on completion of a same-repository PR run. Check out only the protected main revision. Grant only actions, checks, contents, pull-requests and statuses at read level on the observer job. Leave workflow defaults empty and statuses write scoped to the unchanged publisher. Check the workflow and the job setup permission log for absence of write grants including Actions dispatch and status writes. Never test permissions by issuing a write. The publisher runs independently. Observation failure cannot gate publication.

1. Resolve the triggering run and attempt, current PR, main and merge ref. Read complete histories of the candidate, statuses and PR events. Identify missing, denied, ambiguous or truncated data explicitly.
2. Inspect the current run and at most one predecessor. Read the original job logs, check annotations and archives. Verify fresh job bytes independently against their logged checkout, including the two iOS 26 screenshots. Distinguish two verified fresh lanes, one confirmed nonassignment with verified peer proof, unavailable evidence and a hypothetical retain verdict. Measure the same reads again across reopen.
3. Submit complete eligible snapshots to the [offline evaluator](ci-recovery-verifier.md) in comparison mode. Require independent GitHub evidence linking the reopened event to the current run and the previous protected publisher to its triggering run. Inspect the PR timeline’s reopened event for a native run ID and the prior publisher run for a native triggering workflow run. For recovery eligibility the reviewed trust contract at ad67620 explicitly restricts every listed role to the owner. Require repository owner jasontfox (GitHub user ID 4161622) on the repository, PR author, close and reopen actors and both runs’ actor and triggering_actor records. The reopen event actor must independently match the repository owner ID. Count excluded actors as sample gaps. Validate IDs against the actual runs, PR, actors and order. Neither relation has been proven available. The publisher run response inspected for #139 omitted the triggering record. Measure these gaps explicitly and expect no retention where either link is absent. Test missing, wrong and unique links in fixtures and require live corroboration before any pilot. Timing, branch names and PR-supplied text cannot establish those links. Even a positive comparison describes only potential reuse.
4. Emit one sanitized JSON record with the original job links, verification results, artifact IDs, digests, expiry, timing and unavailable data. Keep it only in existing Actions job logs under repository access and retention settings. Reconcile before log expiry and record expired samples as gaps. An independent tester reconciles records with GitHub. Count distinct ordinary PRs, tracking reruns separately. Compare queue times, Mac minutes from assignment to completion, starts and time to protected status using the publisher record separately when it completes later.

## Alternatives considered

A personal token would measure different permissions. Adding reads to the publisher could delay the required status and expose write access to the comparison. A separate workflow would duplicate the trigger and protected checkout. A sibling job costs one Linux invocation per eligible completion and no additional Macs.

## Risks and mitigations

Treat logs, PR data and archives as untrusted. Never run candidate code or print free-form inputs. Bound response sizes, page counts and runtime. Reject partial reads and stale candidates. A race with the protected publisher can leave the latest status unavailable. Report that gap without waiting on or changing the publisher. If access or attribution remains unproven, stop before the pilot. No manufactured failures, reopen probe or activation is authorized. To roll back, remove only the observer job through a reviewed policy PR.

## Detailed implementation plan

Use the comparison interface at ad67620 in docs/designs/ci-runner-reliability-implementation-plan.md. Only the three files below change. No new dependencies.

### 1. Reader and independent fixtures in parallel

The reader builder extends `.github/scripts/pr_recovery.py`. Keep evaluate and the other phases unchanged. Add a compare command accepting only positive decimal run and attempt IDs. Read the workflow_run event JSON (8 MiB maximum) from GITHUB_EVENT_PATH. Use ci_shadow.trusted_main and completion plus publisher’s workflow SHA and ref checks. Require command IDs to match the completed PR event. Reject forks, wrong actors and stale runs before collecting job bytes.

Build the dictionary defined by the [verifier plan](ci-recovery-verifier.md#detailed-implementation-plan) on each reader call. Use shadow_proof.api and _download for GETs only.
Use these paths relative to `repos/jasontfox/funraid/`. Keep the original objects and the verifier’s field names.

| GET path | Input to the reader |
| --- | --- |
| `branches/{branch}` | commit.sha for main and PR head, protected flag for main |
| `pulls?state=all&head=jasontfox:{branch}` | pulls list, including number, user, state, base and head. Use the sole matching open record as pr. |
| `actions/workflows/456963401/runs?event=pull_request&head_sha={head}` | workflow_runs list and total_count |
| `actions/runs/{id}` | current or protected publisher run, including trigger if supplied |
| `actions/runs/{id}/attempts/{attempt}` and its `/jobs` subpath | attempt record and jobs with total_count |
| `actions/runs/{id}/artifacts` | artifacts with total_count |
| `actions/jobs/{job}/logs` and `actions/artifacts/{artifact}/zip` | original bytes |
| `check-runs/{check}` and its `/annotations` subpath | app, conclusion, head_sha, details_url, output.annotations_count and annotation list |
| `issues/{pr}/timeline` | event, actor, created_at and run_id if present |
| `commits/{head}/statuses` | context, state, creator, target_url and created_at |

GitHub’s [timeline permissions](https://docs.github.com/en/rest/issues/timeline#list-timeline-events-for-an-issue) allow pull-requests read alone. If the job token fails this read, record a timeline transport failure and stop comparison. Do not widen permissions automatically.

- Resolve the open PR with ci_shadow.pull_identity on the open subset of the branch history. Use pull_merge and fetch each distinct logged selector commit by validated SHA without checkout. Read all candidate workflow runs filtered by head SHA and pull_request event. Validate related entries and order by creation time. Do not choose among tied timestamps.
- For lists request 100 records per page, up to ten pages. Require a terminal short page, unique IDs where available and exact stable total_count for wrapped responses. Reject an inconsistent count or full last page. Check annotation totals against the check record. Never follow supplied URLs. Build paths only from fixed repository constants, validated positive IDs, validated SHAs or encoded branch names.
- Read attempts, jobs, artifacts and selector and gate logs for the current and sole previous related run. For each simulator job read its check and annotations via the validated check_run_url ID. For fresh success read the job log and only the original named archives for that attempt. Enforce existing 8 MiB metadata and selector/gate limits, 64 MiB simulator log, 1 MiB evidence and 8 MiB image limits.
- Inspect timeline, statuses and prior failure publisher even if associations are empty. Require the exact canonical status target before fetching a publisher run. Only use the run_id supplied by GitHub on the reopened timeline event and the workflow_run supplied on the publisher run if present. Never fill gaps from nearby timestamps or copy a source record into the publisher. Report absent fields as gaps. Use the evaluator’s own independent reread for possible retention.

Inspect evidence even on first runs. Use _checkout, _jobs, _nonassignment and _proof to distinguish availability from eligibility. Verify both current fresh proofs before reporting potential retention. Reuse evaluate in compare mode and allow only a hypothetical retain, never verified. Missing linkage or proof means fresh. Stale or invalid candidates block or are ignored if superseded. Do not add a wait for a concurrent publisher.

Write one JSON object to stdout. Include evaluator verdict and reason, numeric run, attempt and PR, validated commit identities, elapsed milliseconds, fixed gap codes, per-run lane outcomes, canonical job URLs, timestamps, assigned flags, verified artifact IDs, digests and earliest expiry. Never serialize raw records, logs, API error strings or tokens. Return zero for completed negative comparisons including absent attribution. Return nonzero with a fixed failure code for invalid invocation, denied or failed requests, oversized responses or broken pagination. Keep transport failure visible even when evaluate catches a reader exception.

Before allowing a retain result, the command independently calls _proof on each successful current lane on the same snapshot that evaluate reads. Bind the job, selector commit, ordered parents and tree, log receipts, full inventories, targeted inventory and PNGs. If either current proof fails or disappears on reread, suppress retention, clear origins and links and report fresh/unavailable. Test missing and corrupt current bytes with successful job conclusions.

Use exactly the evaluator fields plus these JSON keys. Keep unavailable values null, lists empty, and times in UTC ISO 8601. Include only validated scalar values. Test the full shape.

- `run_id`, `attempt` are positive integers, `elapsed_ms` a nonnegative integer. `gaps` is a list of unique codes from invalid_invocation, transport, timeline, pagination, candidate, history, reopen_link, publisher_link, check, log, archive, proof, status. Use block/invalid_current on invocation or transport failure.
- `observations` is a list ordered by run creation and lane. Each record has `run_id`, `attempt`, `job_id` (positive integers), `lane` (26 or 27 as text), `url` (canonical job URL), `created_at`, `started_at`, `completed_at` (job timestamps), `assigned` (boolean), `outcome` (verified, unassigned, skipped, failed or unavailable), `artifacts` (map of verified name to id and digest as in recovery_proof), and `expires_at` (earliest verified expiry). Only verified records carry artifacts and expiry.

The tester extends `.github/scripts/test_evidence_recovery.py` using synthetic fixture transport. Test both orders, single healthy pair, first-run missing lane, absent and conflicting links, empty PR associations, regenerated merge SHAs, failed tests, supersession, missing bytes and changing reads. Exercise denied grants, truncated and duplicated pages, oversized inputs, forged URLs and hostile text. Assert one sanitized record, exit status and absence of writes. No live probe.

### 2. Wire only after command tests pass

The workflow builder appends a sibling observe job in `.github/workflows/ci-shadow.yml`. Copy publish’s event guard, pinned checkout with persist-credentials false and trusted SHA, Linux runner and 15-minute timeout. Grant only actions, checks, contents, pull-requests and statuses at read level. No needs, shared concurrency, outputs, artifacts or secrets. Set GH_TOKEN from github.token and RUN_ID and ATTEMPT from github.event.workflow_run.id and run_attempt in the command step environment. Run `python3 -B .github/scripts/pr_recovery.py compare --run-id "$RUN_ID" --attempt "$ATTEMPT"`. The tester checks exact read grants, checkout and command and unchanged publisher. A failed comparison job remains visible and has no dependency path to publish.

### 3. Acceptance

Run the verifier plan’s complete discovery and pinned recipes, git diff --check and compare the publisher byte-for-byte with main. Require all tests to pass and no positive result for the specified negative controls. Obtain owner review of the final head and verify both Fresh job links and original evidence, the latest successful protected status on that exact SHA, and the landed ordered parents and tree against the tested merge per CONTRIBUTING.md. The observer first runs from main on subsequent completions. Require independent reconciliation of six ordinary PRs, job token permissions, proof availability across a qualifying reopen, unique event attribution, and zero extra Mac starts or status writes. Any gap keeps the pilot blocked. Even after these checks the owner must authorize pilot operation separately.
