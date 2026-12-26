# Verify cancellation of the partial dashboard response

## Failure and scope

The prose-only change in [trial PR #106](https://github.com/jasontfox/funraid/pull/106) produced a new Git tree. The [iOS 26 divergent trial](https://github.com/jasontfox/funraid/actions/runs/51862700845/job/160346772184) failed at ArrayManagementClientTests.swift line 123. One request started and the client timed out as expected. The shared fixture counted two stop callbacks. It cannot identify a late callback from another test or a second callback for the same load.

The [read-only CI observer](ci-shadow.md) [rejected the failed run](https://github.com/jasontfox/funraid/actions/runs/51866859824) as ineligible for reuse. Preserve that result. Do not retry it.

## Decision

In FunraidTests/ArrayManagementClientTests.swift give the single incomplete reply a test-owned cancellation probe. ArrayTransportFixture is a URLProtocol subclass that dequeues a Reply for each request in startLoading(). Store the probe on that Reply and copy its reference into the serving ArrayTransportFixture instance before delivering any response bytes. Have stopLoading() mark only its own instance’s probe. Synchronize access across URL loading and test threads. Record whether that load stopped. A repeated callback for one load still represents one cancelled request. Other loads cannot satisfy the check. Remove the shared cancellation count. Keep the existing request recording, deadline, bounded wait and production client unchanged.

## Alternatives and limits

Accepting any positive global count could hide a missing cancellation. Filtering by test generation still counts repeated stops for one load. A probe tied to the incomplete reply handles both cases without changing client behavior. It establishes that URL loading stopped, but cannot identify which deadline mechanism triggered the stop. Install the probe before the first response callback to avoid missing an immediate cancellation.

## Acceptance

Require a timeout, exactly one recorded request and a stop for that incomplete response. Unrelated or missing stops must leave the probe unset. One or more stops of the same load must report one cancelled request. Keep the [expected test identifiers](ci-baseline-cases.json), targeted suites and screenshots intact. This test policy change requires owner acknowledgement of the exact PR head. Verify new GitHub-hosted [evidence](ci-evidence.md) for the targeted iOS 26 tests with both screenshots, then the full suites on iOS 26 and iOS 27. After promotion to main, use a new prose-only trial to verify that a changed tree alone prevents reuse even when code and test policy are identical. Require two passing jobs and two Fresh predictions indicating no prior match. Roll back through a reviewed revert if isolation fails. No release or signing.

## Detailed Implementation Plan

### Fixture and independent controls

The builder edits only FunraidTests/ArrayManagementClientTests.swift.

1. Inside ArrayTransportFixture add a final Sendable class CancellationProbe containing a Mutex initialized to false, an isStopped getter and a markStopped() method that sets true under the lock.
2. Replace Reply.incomplete with an optional CancellationProbe named cancellation defaulting to nil. Hold a Mutex<CancellationProbe?> initialized to nil per fixture instance.
3. After selecting a valid reply, store its probe in the per-instance mutex before didReceive. Finish loading only for replies without a probe.
4. In stopLoading() read the instance reference under lock and mark it outside the lock. Remove State.cancellations and its static accessor.

In testDeadlineCancelsPartialDashboardBody create one probe and pass it with the partial body. Poll !probe.isStopped using the existing 30 waits of 10 ms. Assert probe.isStopped after the single request check. Keep the 0.2 second deadline and timedOut assertion.

In parallel with editing, the tester prepares disposable iPhone 17e simulators on macbook over direct SSH. Wait for the verified builder push. Then in a disposable checkout of that exact commit, append a temporary XCTest method in the same file.
In that temporary file define a final NSObject conforming to URLProtocolClient with empty callback implementations. Keep one strong reference named sink for the test duration. The test calls the fixture directly, without a session.

```swift
let probe = ArrayTransportFixture.CancellationProbe()
ArrayTransportFixture.reset([
    .init(code: 200, body: Data()),
    .init(code: 200, body: Data([123]), cancellation: probe)
])
func load(_ path: String) -> ArrayTransportFixture {
    let request = URLRequest(url: URL(string: "https://array.example/" + path)!)
    return ArrayTransportFixture(request: request, cachedResponse: nil, client: sink)
}
let first = load("complete")
let partial = load("partial")
first.startLoading()
partial.startLoading()
XCTAssertFalse(probe.isStopped)
first.stopLoading()
XCTAssertFalse(probe.isStopped)
partial.stopLoading()
XCTAssertTrue(probe.isStopped)
partial.stopLoading()
XCTAssertTrue(probe.isStopped)
withExtendedLifetime(sink) {}
```
Run ArrayManagementClientTests on iOS 26.5 with Xcode 27.3, then discard the harness and run the original class on both iOS 26.5 and 27.2 from the clean commit. Record exit codes and clean up the disposable files and devices.

Create each device once. Set UDID to "$IOS26" for both 26.5 runs and "$IOS27" for the 27.2 run. Require exit zero and all eight tests passing with the harness, seven on each clean run.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
device=com.apple.CoreSimulator.SimDeviceType.iPhone-17e
IOS26=$(xcrun simctl create "Deadline 26 $$" "$device" com.apple.CoreSimulator.SimRuntime.iOS-26-5)
IOS27=$(xcrun simctl create "Deadline 27 $$" "$device" com.apple.CoreSimulator.SimRuntime.iOS-27-2)
UDID="$IOS26"  # Change to UDID="$IOS27" for the last run.
xcodebuild test -project Funraid.xcodeproj -scheme Funraid -destination "platform=iOS Simulator,id=$UDID" -only-testing:FunraidTests/ArrayManagementClientTests CODE_SIGNING_ALLOWED=NO
```

### Integration

Require passing controls and clean simulator runs before opening the owner PR to develop. Include the exact head acknowledgement from the [observer design](ci-shadow.md). Verify the new iOS 26 and iOS 27 simulator evidence independently from the reviewed candidate using the [collection procedure](ci-evidence-results.md). Expect the advisory observer on main to reject policy drift until promotion. Stop on any unexplained failure. Follow the [shadow trials](ci-shadow.md) for non-delivering promotion, sync and a disposable prose-only PR. Record hosted links, trees and outcomes in the PR. Never dispatch delivery.
