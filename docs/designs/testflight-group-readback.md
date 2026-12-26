# Verify TestFlight group access on an accepted build

## Problem statement

[Both attempts](https://github.com/jasontfox/funraid/actions/runs/51964480543) verified build identity, processing and en-US notes for 0.25.1 (1079). The owner confirmed internal availability. The [parser](../../.github/scripts/testflight_notes.py) reports the same malformed resource error for several different optional fields. The original payload was never logged. We cannot identify the failing assumption from that log.

## Goals and non-goals

Prove the exact build is available in the intended internal group with a GET-only check. Retain the existing identity, processing, notes and bounded polling checks. Do not change group membership, notes, signing, upload, Apple permissions or the existing delivery counter. Tester receipt is separate.

## Proposed architecture

Follow the [Apple API schema](https://developer.apple.com/app-store-connect/api/). Fetch beta detail from the verified build’s own endpoint. The reverse build relationship is optional. Check it when supplied and reject contradictory data. Require IN_BETA_TESTING. Request explicit [group fields](https://developer.apple.com/documentation/appstoreconnectapi/betagroup/attributes-data.dictionary) from the verified app. Ignore external groups. Select exactly one internal group with explicit all-builds access. If Apple omits the optional flag, only a sole internal group can qualify. An explicit false never qualifies.

Independently require the exact build ID in the selected group’s own builds relationship even for automatic groups. A flag identifies the target group but cannot substitute for membership. An empty or missing match polls until the existing deadline. Reject malformed or paginated responses. Request the maximum page size of 200. If Apple paginates, pause and verify the specific build in App Store Connect manually before proceeding. Stopping on overflow avoids trusting a response-supplied URL or processing an incomplete group inventory. Give fixed stage-specific errors without payloads.

After promotion and sync, a temporary manual workflow checks the accepted pilot.

1. Accept only workflow_dispatch without inputs in jasontfox/funraid. Require the owner, protected develop and first attempt as specified below.
2. Use the existing testflight environment. Pin checkout to github.sha with persisted credentials disabled. Verify that the protected develop API tip still equals github.sha before the step with Apple secrets.
3. Pin version, number, Apple build ID and tagged notes digest. Use the production verifier with a GET-only transport guard and require unchanged notes.
4. Remove the check from main during bootstrap. The retained develop copy remains subject to the existing environment restrictions until transfer.

## Alternatives considered

Repeating the upload risks a duplicate submission. Repeating the old metadata job already returned the same error. Logging Apple payloads could expose group or tester information. The current filtered builds query limits results to the candidate but relies on optional embedded group fields. The dedicated group relationship returns build identifiers directly at the cost of reading other identifiers and requiring manual verification on overflow.

## Risks and mitigations

Test missing, conflicting and malformed responses independently. Verify the exact accepted pilot through protected CI before freezing develop. A failed readback pauses bootstrap for a reviewed repair. Keep the owner-confirmed result and the automated result separate.

## Detailed Implementation Plan

Prepare both builders’ changes and the tester’s fixtures in parallel. Integrate each phase with its tests before pushing. Use only the files listed below.

### Phase 1. Parser and fixtures

- Parser builder — Modify `.github/scripts/testflight_notes.py`. Preserve existing callers. Add keyword-only expected_build_id=None to verify. When supplied, require exact identity before reading notes and an exact existing en-US localization without mutation. Preserve live upsert otherwise. Add read_only=False to Apple. When true, reject any non-GET or body before token creation.
- Keep the build-specific detail endpoint without requesting include. Accept absent reverse linkage or links only. Reject explicit null, wrong type or conflicting IDs. Keep state handling. Request limit 200 and fields[betaGroups]=isInternalGroup,hasAccessToAllBuilds on the app groups endpoint.
- Require boolean isInternalGroup for every group. Ignore external groups. For internal groups accept omitted hasAccessToAllBuilds or a boolean only. Reject null, wrong types, duplicate JSON keys and duplicate resource IDs. Apply the selection rules above. Require the exact ID in GET /betaGroups/{escaped group ID}/relationships/builds with limit 200 using collection(..., "builds"). Preserve document’s rejection of nonempty links.next and the polling budget. Prefix errors with detail, groups or membership and preserve safe fixed messages.
- Tester — Modify `.github/scripts/test_evidence_notes.py`. Update requests and identifier fixtures. Cover omitted and contradictory linkage, ambiguous and external groups, absent and false flags, multiple IDs, malformed, duplicate, missing and paginated membership, timeout and stage errors. Test wrong identity and notes, transport refusal before credentials and live upsert. Require `python3 -B -m unittest discover -s .github/scripts -p test_evidence_notes.py` from the root.

### Phase 2. Protected readback

- Workflow builder — Create `.github/workflows/pilot-readback.yml` and `.github/scripts/pilot_readback.py`. After phase 1 passes, integrate a 25-minute ubuntu-latest job with contents read only and the existing pinned checkout. Require this job condition.

```
github.event_name == 'workflow_dispatch' && github.repository == 'jasontfox/funraid' &&
github.actor == 'jasontfox' && github.triggering_actor == 'jasontfox' &&
github.ref == 'refs/heads/develop' && github.ref_protected && github.run_attempt == '1'
```

- In a separate step with GH_TOKEN from github.token require `test "$(gh api repos/jasontfox/funraid/branches/develop --jq 'select(.protected == true) | .commit.sha')" = "$GITHUB_SHA"`. Any lookup failure or mismatch stops the job. Scope the three existing App Store Connect secrets to the Python step.
- Verify release-notes/0.25.1.md SHA-256 7a974518787bedd5877d1db016cd8e47883f792af2997ff70118770082da2708. Remove its final LF and call verify with Apple(budget, read_only=True), version 0.25.1, number "1079" and expected_build_id="c6e861e2-0579-4732-b313-ebc46d16b735". Require verified notes, valid processing and verified group availability. Emit only the existing sanitized report and fixed errors.
- Tester — Create `.github/scripts/test_evidence_pilot.py`. Check digest, identity, pinned invocation and workflow guards. Require `actionlint .github/workflows/pilot-readback.yml` and `python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py'` from the root. Repeat the Python command on a clean copy via SSH macbook.

### Delivery and rollback

Review the combined diff before the owner policy acknowledgment. Require fresh iOS 26 targeted and full plus iOS 27 full hosted proofs on one attempt and protected observer verification through develop and release PRs. Reconcile main to develop and verify both refs. Dispatch the read-only workflow once on protected develop and require the pinned result. If readback fails, keep delivery paused and use the stage to direct a reviewed repair. Revert via protected PR if necessary. Never rebuild the accepted pilot.
