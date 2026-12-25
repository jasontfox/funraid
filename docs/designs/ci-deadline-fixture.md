# Verify cancellation of the partial dashboard response

## Failure and scope

[Trial PR #106](https://github.com/jasontfox/funraid/pull/106) changed only prose to create a previously untested Git tree. The [iOS 26 divergent trial](https://github.com/jasontfox/funraid/actions/runs/51862700845/job/160346772184) failed at ArrayManagementClientTests.swift line 123. One request started and the client timed out as expected. The shared fixture counted two stop callbacks. It cannot identify a late callback from another test or a second callback for the same load. The [read-only CI observer](ci-shadow.md) [rejected the failed run](https://github.com/jasontfox/funraid/actions/runs/51866859824) as ineligible for reuse. Preserve that result. Do not retry it.

## Decision

In FunraidTests/ArrayManagementClientTests.swift give the single incomplete reply a test-owned cancellation probe. ArrayTransportFixture is a URLProtocol subclass that dequeues a Reply for each request in startLoading(). Store the probe on that Reply and copy its reference into the serving ArrayTransportFixture instance before delivering any response bytes. Have stopLoading() mark only its own instance’s probe. Synchronize access across URL loading and test threads. Record whether that load stopped. A repeated callback for one load still represents one cancelled request. Other loads cannot satisfy the check. Remove the shared cancellation count. Keep the existing request recording, deadline, bounded wait and production client unchanged.

## Alternatives and limits

Accepting any positive global count could hide a missing cancellation. Filtering by test generation still counts repeated stops for one load. A probe tied to the incomplete reply handles both cases without changing client behavior. It establishes that URL loading stopped, but cannot identify which deadline mechanism triggered the stop. Install the probe before the first response callback to avoid missing an immediate cancellation.

## Acceptance

Require a timeout, exactly one recorded request and a stop for that incomplete response. Unrelated or missing stops must leave the probe unset. One or more stops of the same load must report one cancelled request. Keep the case inventory, targeted suites and screenshots intact. This test policy change requires owner acknowledgement of the exact PR head. Verify new GitHub-hosted [evidence](ci-evidence.md) for iOS 26 targeted and full tests with screenshots and iOS 27 full tests. After promotion to main, repeat the prose-only trial on a new tree. Require two passing jobs and two Fresh predictions indicating no prior match. Roll back through a reviewed revert if isolation fails. No release or signing.
