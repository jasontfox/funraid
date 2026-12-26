# Verify TestFlight group access on an accepted build

## Problem statement

[Both attempts](https://github.com/jasontfox/funraid/actions/runs/51964480543) verified build identity, processing and en-US notes for 0.25.1 (1079). The owner confirmed internal availability. The [parser](../../.github/scripts/testflight_notes.py) reports the same malformed resource error for several different optional fields. The original payload was never logged. We cannot identify the failing assumption from that log.

## Goals and non-goals

Prove the exact build is available in the intended internal group with a GET-only check. Retain the existing identity, processing, notes and bounded polling checks. Do not change group membership, notes, signing, upload, Apple permissions or the existing delivery counter. Tester receipt is separate.

## Proposed architecture

Follow the [Apple API schema](https://developer.apple.com/app-store-connect/api/). Fetch beta detail from the verified build’s own endpoint. The reverse build relationship is optional. Check it when supplied and reject contradictory data. Require IN_BETA_TESTING. Request explicit [group fields](https://developer.apple.com/documentation/appstoreconnectapi/betagroup/attributes-data.dictionary) from the verified app. Ignore external groups. Select exactly one internal group with explicit all-builds access. If Apple omits the optional flag, only a sole internal group can qualify. An explicit false never qualifies.

Independently require the exact build ID in the selected group’s own builds relationship even for automatic groups. A flag identifies the target group but cannot substitute for membership. An empty or missing match polls until the existing deadline. Reject malformed or paginated responses. Request the maximum page size of 200. If Apple paginates, pause and verify the specific build in App Store Connect manually before proceeding. Stopping on overflow avoids trusting a response-supplied URL or processing an incomplete group inventory. Give fixed stage-specific errors without payloads.

After promotion and sync, a temporary manual workflow checks the accepted pilot.

1. Accept only workflow_dispatch without inputs in jasontfox/funraid. Require actor and triggering actor jasontfox, exact refs/heads/develop, ref_protected true and attempt one.
2. Use the existing testflight environment. Pin checkout to github.sha with persisted credentials disabled. Verify that the protected develop API tip still equals github.sha before the step with Apple secrets.
3. Pin version, number, Apple build ID and tagged notes digest. Use the production verifier with a GET-only transport guard and require unchanged notes.
4. Remove the check from main during bootstrap. The retained develop copy remains subject to the existing environment restrictions until transfer.

## Alternatives considered

Repeating the upload risks a duplicate submission. Repeating the old metadata job already returned the same error. Logging Apple payloads could expose group or tester information. The current filtered builds query limits results to the candidate but relies on optional embedded group fields. The dedicated group relationship returns build identifiers directly at the cost of reading other identifiers and requiring manual verification on overflow.

## Risks and mitigations

Test missing, conflicting and malformed responses independently. Verify the exact accepted pilot through protected CI before freezing develop. A failed readback pauses bootstrap for a reviewed repair. Keep the owner-confirmed result and the automated result separate.
