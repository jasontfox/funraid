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

## Detailed Implementation Plan

### Parallel changes

The parser builder owns .github/scripts/testflight_notes.py. Preserve verify’s existing callers. Add a keyword-only expected_build_id defaulting to None. When supplied, require exact identity before reading notes and require an exact existing en-US localization without mutation. Preserve live upsert behavior otherwise. Add a read_only flag to Apple that rejects any non-GET or body before token creation.

In confirm_availability retain the build-specific detail endpoint without requesting include. Validate supplied reverse linkage and allow omission or links only. Reject explicit null, wrong type or conflicting IDs. Keep the existing state handling. Request limit 200 and fields[betaGroups]=isInternalGroup,hasAccessToAllBuilds on the app groups endpoint. Reject invalid internal flags. Validate present internal all-builds values as booleans. Use the selection rules above. Require the build ID in GET /betaGroups/{escaped group ID}/relationships/builds with limit 200 using collection(..., "builds"). Keep the existing poll budget. Prefix failures with the current stage (detail, groups or membership) and preserve fixed safe errors.

The workflow builder owns .github/workflows/pilot-readback.yml and .github/scripts/pilot_readback.py. Use a 25-minute ubuntu-latest job with contents read only and the existing pinned checkout. Apply the guards above, using gh api with github.token in a separate step. Scope only the three existing App Store Connect secrets to the Python step. Verify release-notes/0.25.1.md SHA-256 7a974518787bedd5877d1db016cd8e47883f792af2997ff70118770082da2708. Remove its final LF and call verify with Apple(budget, read_only=True), version 0.25.1, number "1079" and expected_build_id="c6e861e2-0579-4732-b313-ebc46d16b735". Require verified notes, valid processing and verified group availability. Emit only the existing sanitized report and fixed errors.

The tester owns .github/scripts/test_evidence_notes.py and a pilot test module matching test_evidence*.py. Update expected requests and identifier fixtures. Test absent reverse linkage, contradictory linkage, ambiguous and external groups, missing and false flags, multiple build IDs, malformed, duplicate, missing and paginated membership, timeout and stage errors. Cover wrong build ID, digest and notes, transport refusal before credentials, existing live upsert and the workflow guards. Run all evidence tests on Linux and via SSH macbook after integration. Check workflow syntax with actionlint.

### Delivery and rollback

Review the combined diff before the owner policy acknowledgment. Require fresh hosted tests and protected verification through develop and release PRs. Reconcile main to develop and verify both refs. Dispatch the read-only workflow once on protected develop and require the pinned result. If readback fails, keep delivery paused and use the stage to direct a reviewed repair. Revert via protected PR if necessary. Never rebuild the accepted pilot.
