# Bootstrap protected main

## Problem statement

[The pilot](https://github.com/jasontfox/funraid/pull/125) proved that promotion and reconciliation can reuse the same tests. Each still requires another merge. A PR currently evaluates its own policy, and the protected observer cannot issue a required result.

## Goals and non-goals

Move integration to main. Verify PRs from protected code before publishing a status on the exact head. Keep the existing delivery workflow identity and manual input contract. Reserve 0.25.2 for review without tagging or shipping. Defer required checks, environment transfer and live release. Do not change app behavior.

## Proposed architecture

### Freeze and bootstrap

Freeze ordinary merges and develop deployments. Main e947999 and rollback develop c6b1369 have the same tree. Keep develop protected, inactive and eligible for the existing testflight environment. Enable merge commits only and leave automatic branch deletion off. Preserve independent worktrees. Remove the pilot readback workflow from main. Keep the [production parser](testflight-group-readback.md) used after upload to verify Apple processing, notes and group membership. Only the one-time build 1079 check retires.

Use one owner-authored feature PR directly to main. The previous observer expects a release branch and cannot authorize this bootstrap. Require independent manual review, one exact current-head policy acknowledgment, fresh hosted iOS 26 and 27 results from the same attempt, verified artifacts and screenshots, and skipped upload and confirmation. Recheck the PR, exact ordered parents and tested tree before a merge commit. Check the fetched landed tree before lifting the freeze. Any movement requires regeneration.

### Evidence definitions

- The owner includes exactly one PR body line `CI policy reviewed: <sha>` with the full lowercase 40-character head ID on policy changes.
- GitHub prepares the candidate at `refs/pull/N/merge`. Fetch that ref without executing it. The candidate checkout, event SHA and verified two-parent merge must match. Compare complete Git trees including file modes for reuse.
- The [simulator gate](ci-develop-gate.md) checks two lanes. iOS 26 runs targeted and full tests and exports two screenshots. iOS 27 runs the full suite. Each [proof](ci-evidence.md) joins the original hosted job and log with its verified manifest, case inventory, toolchain, policy and artifact digests.
- The gate emits one `FUNRAID_PROOF` marker per lane in its log. The protected reader runs the verifier from main against the original records. Only an original job with valid unexpired proof on the exact tree can substitute for a new job. A skipped job is never a source.

### Candidates

Use Internal TestFlight for PRs to main and manual dispatch. Drop automatic push runs. For every PR resolve one open owner-authored same-repository PR, its live branch and synthetic merge with current main first and head second. Require checkout equality. Policy changes require one exact owner acknowledgment and both lanes fresh. Preserve bounded original-proof reuse for identical trees. Only a nonempty diff of ordinary Markdown files in explicitly allowed prose paths may skip both lanes with a distinct docs marker. Never exempt dispatch, release inputs, instructions or mixed changes.

### Protected publisher

Replace the [observer](../../.github/workflows/ci-shadow.yml) entry point with a completion workflow on protected default main. Only this job has statuses write. Pin checkout to the protected workflow SHA and never execute candidate code. Use read-only API calls and Git objects for PR identity and evidence, including the workflow blob. Treat a changed workflow as policy. Verify the exact active workflow ID and path, actors, current PR, latest run and attempt, gate, markers and both proofs with the protected reader. Require a compatible proof format for policy changes. Independently recompute docs eligibility and require both jobs actually skipped. Reject credential job execution.

Serialize by head. Post the commit status `Funraid / protected simulator` to the PR head with a link to the publisher run. Recheck protected main, PR, acknowledgment, attempt, source proofs and ordered merge immediately before success. Publish failure on a current attributable invalid run. Ignore stale or unrelated events. Ambiguous identity, write failure or missing evidence blocks manual integration. Require the latest publisher to pass even if an older green status remains. Test source attribution before making any status required in step 6.

### Delivery

Require exact protected main and current tag target in main’s dispatch, proof reader, signing, confirmation and retry checks. Preserve input names, defaults, counter and queue. Keep the existing guards against duplicate uploads. Leave the environment on develop. Do not dispatch the retired develop copy. Add interim operating instructions and set both marketing versions to 0.25.2. Proposed What to Test follows.

> With VoiceOver on, open System Log and confirm that blank rows are announced as “Blank line”. Check that indented messages still read in full. This build also tests the updated TestFlight delivery checks.

## Alternatives considered

A candidate-only check could approve changes to its own verifier. Publishing from protected main keeps that decision separate. Immediately requiring the new status could block recovery before its GitHub app identity is known. Retaining the old develop tip preserves rollback without dual signing access.

## Risks and mitigations

Challenge moved bases, stale heads, reversed parents, forged markers, stale acknowledgment, superseded runs and wrong dispatch refs offline. Do not send a live challenge to the old deployable branch. If bootstrap verification fails, freeze main, revert through a protected PR and check release state before any separately authorized develop deployment.
