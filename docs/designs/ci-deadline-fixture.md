# Verify cancellation of the partial dashboard response

## Failure and scope

The [iOS 26 divergent trial](https://github.com/jasontfox/funraid/actions/runs/51862700845/job/160346772184) failed at ArrayManagementClientTests.swift line 123. One request started and the client timed out as expected. The shared fixture counted two stop callbacks. It cannot identify a late callback from another test or a second callback for the same load. Preserve this failure and the observer's rejection. Do not retry it.

## Decision

In FunraidTests/ArrayManagementClientTests.swift give the single incomplete reply a test-owned cancellation probe. Attach it to the protocol instance serving that reply before delivering any response bytes. Synchronize access across URL loading and test threads. Record whether that load stopped. A repeated callback for one load still represents one cancelled request. Other loads cannot satisfy the check. Remove the shared cancellation count. Keep the existing request recording, deadline, bounded wait and production client unchanged.

## Acceptance

Require a timeout, exactly one recorded request and a stop for that incomplete response. Exercise unrelated, missing and repeated stops independently. Keep the case inventory, targeted suites and screenshots intact. Verify both hosted lanes on the reviewed change and repeat the prose-only divergent comparison after promotion. The policy change requires a current owner acknowledgement and fresh proofs. Roll back through a reviewed revert if isolation fails. No release or signing.
