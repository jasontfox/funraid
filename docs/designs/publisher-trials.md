# Require the protected simulator status

## Problem statement

[Bootstrap](https://github.com/jasontfox/funraid/pull/129) installed a publisher on main. Its tests used simulated status writes. We need live proof that GitHub accepts only the intended result and blocks missing, failed and outdated checks.

## Goals and non-goals

Prove the [publisher](bootstrap-trunk.md) and require its exact commit status on main. Keep main at 17aa9f9, preserve the planned release tree, close every trial unmerged and keep develop inactive. Do not dispatch delivery, tag, release or transfer signing access.

## Proposed architecture

### Before enforcement

Use the [bootstrap evidence definitions](bootstrap-trunk.md#evidence-definitions). The candidate gate checks GitHub’s temporary merge of current main and the PR head. Its log must identify that exact merge and report one FUNRAID_PROOF marker for iOS 26 and one for iOS 27. The protected publisher independently checks both decisions. Upload and confirmation are the two credential jobs and must always skip.

Use disposable owner PRs. Start with this design as a docs-only change. Require two docs markers, a green publisher status and a mergeable PR. Require the candidate gate and protected publisher to agree on the synthetic merge, both skipped simulators and both skipped credential jobs. Confirm the status on the exact head, context `Funraid / protected simulator`, publisher run URL, creator and GitHub Actions app. Associate the publisher run’s check suite with the app ID. Confirm sole owner write access and inspect workflow permissions separately because the app identity is shared.

Add a harmless non-doc change alongside prose. Require new hosted results for both lanes. Compare both iOS 26 action-button screenshots byte for byte with the [baseline](ci-baseline-results.md). Use a separate PR with a different commit but the same tree to prove reuse. Keep the original PR head unchanged so the proof remains attributable. Require both markers to reference its original run, attempt and jobs. Both simulator jobs must skip. On a separate PR use a harmless policy change. Challenge stale and duplicate acknowledgments and require a failed status. Require fresh proofs with a single current acknowledgment. Recheck failure after success. Cover forged docs markers, stale completions and head changes in deterministic offline tests so timing cannot conceal a false approval.

### Enforcement

After closing the initial PRs, recheck refs and access. Add a dedicated main-only active ruleset with no bypass, strict required status checks and the observed app ID and context. Leave the existing protections intact. Verify the effective rules, including admin coverage.

Open another disposable PR behind main. Record GitHub’s actual merge state while the status is absent, after success on the behind head, after merging main into the disposable branch and after an intentional policy rejection. Challenge a same-name result from the owner on a clearly labeled disposable head. Require the wrong source to remain blocked. Confirm a current green head is mergeable. Never invoke a merge to test a block.

## Alternatives considered

Requiring a context without its app would allow another writer to satisfy the rule. Editing the existing ruleset would couple recovery to the original branch protections. An additive rule isolates the change. A local simulation alone cannot prove GitHub’s enforcement behavior.

## Risks and mitigations

Re-read each PR until mergeability settles. Bound retries and distinguish missing capacity from actual failures. A change in main, ownership or the publisher stops the rollout. Preserve evidence outside the worktree. Keep a verified bundle of trial commits before removing any disposable ref. If enforcement fails, stop merges and restore the prior state by disabling only the newly created rule after verifying its identity. Retain existing protections and report the failed trial. Never use a bypass.
