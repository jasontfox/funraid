# Verify TestFlight group access on an accepted build

## Problem statement

[Both attempts](https://github.com/jasontfox/funraid/actions/runs/51964480543) verified 0.25.1 (1079) and its notes. The owner confirmed internal availability. The [parser](../../.github/scripts/testflight_notes.py) reports the same malformed resource error for several different optional fields. The original payload was never logged. We cannot identify the failing assumption from that log.

## Goals and non-goals

Prove the exact build is available in the intended internal group with a GET-only check. Retain the existing identity, processing, notes and bounded polling checks. Do not change group membership, notes, signing, upload, Apple permissions or the existing delivery counter. Tester receipt is separate.

## Proposed architecture

Follow the [Apple API schema](https://developer.apple.com/app-store-connect/api/). Fetch beta detail from the verified build’s own endpoint. The reverse build relationship is optional. Check it when supplied and reject contradictory data. Require IN_BETA_TESTING. Request explicit [group fields](https://developer.apple.com/documentation/appstoreconnectapi/betagroup/attributes-data.dictionary) from the verified app. Ignore external groups. Select exactly one internal group with explicit all-builds access. If Apple omits the optional flag, only a sole internal group can qualify. An explicit false never qualifies.

Independently require the exact build ID in the selected group’s own builds relationship even for automatic groups. A flag identifies the target group but cannot substitute for membership. An empty or missing match polls until the existing deadline. Reject malformed or paginated responses. A 200-item limit covers the pilot history. Stopping on overflow avoids trusting a response-supplied URL or processing an incomplete group inventory. Give fixed stage-specific errors without payloads.

A temporary manual workflow after promotion and sync runs only as the owner on protected develop at its current SHA in the existing testflight environment. Pin the pilot version, build number, Apple build ID and tagged notes digest. Use the same production verifier with writes disabled, including a transport guard. Check readback of the unchanged notes. No caller-controlled inputs. Before accessing secrets require workflow_dispatch in jasontfox/funraid, actor and triggering actor jasontfox, exact refs/heads/develop, ref_protected true, attempt one, and a fresh protected develop API tip equal to github.sha. Pin checkout to that SHA with persisted credentials disabled. Remove this check from main during bootstrap. The retained develop copy remains subject to the existing environment restrictions until transfer.

## Alternatives considered

Repeating the upload risks a duplicate submission. Repeating the old metadata job already returned the same error. Logging Apple payloads could expose group or tester information. A dedicated relationship query provides direct evidence even if optional embedded fields are absent.

## Risks and mitigations

Test missing, conflicting and malformed responses independently. Verify the exact accepted pilot through protected CI before freezing develop. A failed readback pauses bootstrap for a reviewed repair. Keep the owner-confirmed result and the automated result separate.
