# Verify what each hosted simulator tested

## Problem and goals

The baseline identified 221 full cases and 50 targeted cases. A successful job alone cannot show which ran, whether the checkout matched the proposed merge, or which attempt produced a screenshot. Preserve a small, independently checkable record for each fresh hosted result before considering any reduction in testing.

Both existing workflows keep their triggers, read-only simulator permissions, job names, simulator choices and unconditional test responsibilities. Keep the internal delivery counter and signing path unchanged. This increment does not skip tests, publish statuses, grant access, authorize signing or make proof reusable. Continue to require the existing jobs. A recorder or upload failure must be visible and fail its job, even if the tests passed.

## Architecture

Each simulator job checks out the event commit and records the toolchain and selected device. Xcode writes separate private result bundles for the iOS 26 targeted and full runs and iOS 27 full run. The recorder compares test results to the reviewed baseline inventory, exports only the two expected synthetic screenshots on 26 and produces a single JSON file per lane and attempt. Keep existing seven-day PNG access. Retain the JSON archive for 30 days. Keep temporary bundles, logs, paths and credentials out of uploaded evidence. Continue the full iOS 26 run after a targeted failure unless cancelled.

An independent operator runs an offline verifier from a reviewed checkout. It consumes the downloaded archive, trusted policy and separately obtained GitHub records for the exact workflow, run, attempt, job and artifacts. For PRs the API head identifies the proposal. The tested commit must be the independently resolved synthetic merge with the current base and head as ordered parents. For pushes or manual runs the tested commit must equal the event SHA. Recompute its tree and policy digests from Git objects. Check the hosted environment against the measured baseline. A match covers one fresh execution only.

## Trust boundary and acceptance

The repository owner reviews changes to both the recorder and policy. The verifier treats archives as untrusted data. It must reject malformed, oversized or ambiguous inputs before interpreting them, without extracting files to disk or running candidate code. Verify original hosted job identity, successful required steps, matching artifact and content digests, age and distinct passing cases including targeted repetitions. Treat unknown toolchains, missing evidence, partial reruns and local Mac claims as unverified. An archive digest detects substitution. It cannot prove honest behavior by a malicious workflow author.

Require independent acceptance of fresh iOS 26 and 27 results on one candidate and negative fixtures for damaged archives, incorrect identities, stale proofs, toolchain changes, skipped or duplicate cases, missing screenshots and non-hosted sources. Compare actual case IDs and both images with the baseline. Record run and attempt links, sanitized examples and fixture outcomes. The next increment depends on promoting the reviewed verifier to protected main.

## Alternatives, risks and recovery

Storing entire result bundles would retain private paths and extra attachments. Parsing logs alone loses structured case results. A shared write-enabled publisher would expand candidate privileges before the trust model is proven. Use the existing hosted jobs, pinned uploads and Python standard library. Keep offline validation outside the signing environment. Pinning measured tools can cause a safe failure when hosted images change. Investigate differences and update policy through review. On regressions revert the evidence steps through a PR and retain unconditional testing and existing protections.
