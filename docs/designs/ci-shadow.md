# Compare simulator decisions without changing CI

## Problem and scope

A fresh hosted proof shows what one job tested. Before skipping a future run we need to know whether the same evidence would still apply after a merge or promotion. Equal case counts cannot establish that the tested code, toolchain and test inputs match. The existing iOS 26 and iOS 27 workflows stay unconditional. Signing, delivery, branch settings and required checks stay unchanged.

## Read-only comparison

Run a Linux observer from protected main when either simulator workflow completes. For a pull request into develop, independently resolve its current test merge and verify the completed lane using the existing offline verifier. For an integration push, check the current develop tip and the iOS 27 result. Support a separate owner-requested main observation for a release PR, since promotions currently have no simulator trigger. Show missing actual results explicitly. An observation never grants permission to merge, sign or skip tests.

Manual workflow_dispatch takes a release PR number and full head SHA. Require jasontfox as actor and triggering actor, the canonical repository, protected main at the current workflow SHA, and one open owner release branch PR to main at the requested head. Reject any mismatch.

The offline verifier in .github/scripts/verify_evidence.py checks the recorded JSON manifest against the checkout, the GitHub run, job steps, upload logs, archive digests and PNGs. Success establishes one fresh result for that checkout. The [evidence contract](ci-evidence.md) defines the SHA-256 policy digest over workflow, script, test, project and inventory Git entries. Compare it to the protected revision reviewed through a PR.

For each lane, consider only prior successful hosted evidence available before the observed run started. A lane is the targeted and full iOS 26 suites together or the full iOS 27 suite. Compare complete Git trees, including file modes. Require the same reviewed policy, original attempt, expected tests and toolchain. Allow different commits only for identical trees. Verify every selected source with the verifier from main, using its own recorded checkout and authenticated GitHub metadata.

| Prediction | Meaning |
| --- | --- |
| Fresh | No qualifying prior evidence. The simulator should run. |
| Reuse | A qualifying original job already covers these exact inputs. Still run the simulator and compare its result. |
| Reject | The current identity or proof is invalid or cannot be established. Never rely on this observation. |

## Trust and limits

Give the observer only contents, Actions and pull request read access. Check out only the immutable protected revision that started the observer. Fetch candidate commits as Git objects, parse only bounded data and never execute candidate code or restore caches. Keep credentials out of downloads and summaries. Restrict observations to the canonical repository, owner and workflow IDs, and owner-authored same-repository changes. Verify the latest run and attempt and recheck live refs at the end. A moving base, missing merge ref, partial rerun or fork cannot produce a positive match. Distinguish an invalid current run from a failed source lookup, which only loses an optimization.

Limit the search to 20 prior runs per workflow. This can miss older matches. The existing screenshot verification requires available PNGs for a fresh visual comparison, so older iOS 26 evidence may miss even within the 30-day retention window for the JSON test manifest. Reject unfamiliar policy revisions until reviewed on main. The sole-writer assumption remains essential because the repository owner controls test code.

## Acceptance and alternatives

For each comparison record the tested tree, current and prior job links, reason, prediction and actual result. Compare exact case identities, outcomes and screenshot digests. Resolve every mismatch before enabling any reuse. Exercise identical trees, changed trees and a moved base. Verify rejection or fresh testing for forks, wrong workflow, stale attempt, partial rerun, cancellation, policy drift and missing merge refs. Keep the observer advisory even when it fails.

An in-job decision would let the candidate choose its own evidence. Enforcing a status now would make an unproven observer a merge dependency. Use a completion event and a manual promotion check instead. Disable the observer alone if it misclassifies results or creates excessive API traffic.
