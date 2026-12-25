# Verify what each hosted simulator tested

## Problem and goals

The reviewed inventory in docs/designs/ci-baseline-cases.json lists 221 exact case IDs for each full suite and 50 for the additional iOS 26 targeted suite. The toolchains and screenshot digests are in docs/designs/ci-baseline-results.md. A successful job alone cannot show which tests ran, whether the checkout matched the proposed merge, or which attempt produced a screenshot. Preserve a small, independently checkable record for each fresh hosted result before considering any reduction in testing.

Both existing workflows keep their triggers, read-only simulator permissions, job names, simulator choices and unconditional test responsibilities. Keep the internal delivery counter and signing path unchanged. This increment does not skip tests, publish statuses, grant access, authorize signing or make proof reusable. Continue to require the existing jobs. A recorder or upload failure must be visible and fail its job, even if the tests passed.

## Existing responsibilities

A lane means one simulator configuration. The iOS 26 tests workflow runs Docker and action button tests, exports and uploads screenshots, then runs the full scheme. Internal TestFlight runs the iOS 27 full scheme and reserves build numbers as 1000 plus its workflow run number. Only a protected develop dispatch with the switch enabled can upload a build. Both simulator jobs have contents read permission only. Each rerun increments the attempt within the same run. Match the successful checkout, device selection, test, applicable screenshot and evidence steps on that attempt.

## Architecture

Each simulator job checks out the event commit and records the actual Git HEAD and tree before testing, confirms both again at collection, and records the toolchain and selected device. Xcode writes separate private result bundles for the iOS 26 targeted and full runs and iOS 27 full run. The recorder compares test results to the reviewed baseline inventory, consumes the existing iOS 26 export of the two expected synthetic screenshots and produces a single JSON file per lane and attempt. Keep existing seven-day PNG access. Retain the JSON archive for 30 days. Keep temporary bundles, logs, paths and credentials out of uploaded evidence. Continue the full iOS 26 run after a targeted failure unless cancelled.

An independent operator runs an offline verifier from a reviewed checkout. It consumes the downloaded archive, trusted policy and separately obtained GitHub records for the exact workflow, run, attempt, job and artifacts. For PRs, the GitHub API head SHA identifies the proposed commit. The tested commit must be the GitHub test merge resolved independently at refs/pull/N/merge with the current base and head as ordered parents. For pushes or manual runs the tested commit must equal the event SHA. Require the recorded checkout SHA to match that independently expected commit. Recompute its tree and policy digests from Git objects. Check the hosted environment against the reviewed configuration in the verifier checkout, derived from the baseline toolchains. A match covers one fresh execution only.

The operator uses authenticated GitHub API reads over HTTPS from a separate trusted process. Save the responses and downloads in a private directory outside candidate control. Compare repository and owner IDs, workflow ID and path, event, head, actors, latest attempt, hosted runner and successful job steps. Match artifact name, ID and SHA-256 to that job’s upload log, verify the downloaded bytes and enforce expiry. The offline verifier trusts the operator’s acquisition process. It cannot authenticate arbitrary copies of API responses. Refresh records before relying on them.

## Trust boundary and acceptance

The repository owner reviews changes to both the recorder and policy. The verifier treats archives as untrusted data. It must reject malformed, oversized or ambiguous inputs before interpreting them, without extracting files to disk or running candidate code. Verify original hosted job identity, successful required steps, matching artifact and content digests, age and distinct passing cases including targeted repetitions. Treat unknown toolchains, missing evidence, partial reruns and local Mac claims as unverified. An archive digest detects substitution. It cannot prove honest behavior by a malicious workflow author.

Require independent acceptance of fresh iOS 26 and 27 results on one candidate and negative fixtures for damaged archives, incorrect identities, stale proofs, toolchain changes, skipped or duplicate cases, missing screenshots and non-hosted sources. Compare actual case IDs and both images with the baseline. Record run and attempt links, sanitized examples and fixture outcomes. The next increment depends on promoting the reviewed verifier to protected main.

## Alternatives, risks and recovery

Storing entire result bundles would retain private paths and extra attachments. Parsing logs alone loses structured case results. A shared write-enabled publisher would expand candidate privileges before the trust model is proven. Use the existing hosted jobs, upload actions pinned by full commit SHA and Python standard library. Keep offline validation outside the signing environment. Pinning measured tools can cause a safe failure when hosted images change. Investigate differences and update policy through review. On regressions revert the evidence steps through a PR and retain unconditional testing and existing protections.
