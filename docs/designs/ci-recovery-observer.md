# Observe simulator recovery on ordinary pull requests

## Problem statement

PR #137 lost a different hosted Mac on each of two attempts. A second run could save duplicate execution only if a trusted reader can still verify the first job and attribute the new run to an owner reopening the same PR. The offline verifier proved neither property on GitHub. PR #139 also waited about ten minutes for iOS 27 before it started. Queue time alone cannot establish nonassignment.

## Goals and non-goals

Measure what the protected workflow token can actually read. Compare the next six ordinary PRs after this lands and extend observation until a qualifying miss and uniquely attributable reopen occur. Record sampling gaps and the cost of checking proof. Never schedule work, change a status, transfer evidence to new storage or approve a merge. Leave full retries and delivery unchanged.

## Proposed architecture

Run a separate Linux job in the protected publisher workflow on completion of a same-repository PR run. Check out only the protected main revision. Read Actions, checks, contents, PRs and commit statuses with the job’s own read-only token. The publisher runs independently. Observation failure cannot gate publication.

1. Resolve the triggering run and attempt, current PR, main and merge ref. Read complete histories of the candidate, statuses and PR events. Identify missing, denied, ambiguous or truncated data explicitly.
2. Inspect the current run and at most one predecessor. Read the original job logs, check annotations and archives. Verify fresh job bytes independently against their logged checkout, including the two iOS 26 screenshots. Distinguish a healthy first pair, a first miss with available peer proof, an ineligible run and a possible retry. Measure the same reads again across reopen.
3. Submit complete eligible snapshots to the [offline evaluator](ci-recovery-verifier.md) in comparison mode. Require independent GitHub evidence linking the reopened event to the current run and the previous protected publisher to its triggering run. Leave missing links unresolved. Timing, branch names and PR-supplied text cannot establish those links. Even a positive comparison describes only potential reuse.
4. Emit one sanitized JSON record with the original job links, verification results, artifact IDs, digests, expiry, timing and unavailable data. An independent tester reconciles records with GitHub. Count distinct ordinary PRs, tracking reruns separately. Compare queue times, acquired minutes, starts and time to protected status using the publisher record separately when it completes later.

## Alternatives considered

A personal token would measure different permissions. Adding reads to the publisher could delay the required status and expose write access to the comparison. A separate workflow would duplicate the trigger and protected checkout. A sibling job costs one Linux invocation per eligible completion and no additional Macs.

## Risks and mitigations

Treat logs, PR data and archives as untrusted. Never run candidate code or print free-form inputs. Bound response sizes, page counts and runtime. Reject partial reads and stale candidates. A race with the protected publisher can leave the latest status unavailable. Report that gap without waiting on or changing the publisher. If access or attribution remains unproven, stop before the pilot. No manufactured failures, reopen probe or activation is authorized. To roll back, remove only the observer job through a reviewed policy PR.
