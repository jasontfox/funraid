# Check for updates from a container

## Goal

In 0.24.0 someone viewing one container must return to Docker to check for newer images. Let them run that same check from detail and see the selected row’s refreshed status in place. Keep installation separate. The [approved design](funraid-ui-improvements/actions.png) shows the detail button and the existing list treatment.

## User journey

When the selected container is present, show **Check for Updates** in Actions immediately after the existing Update controls and any WebGUI verification guidance, before runtime and Web UI controls. Use the same bordered magnifying-glass button as the list. Show “Checks all containers on this server.” directly beneath it, including during progress. Make the scope available to VoiceOver and allow wrapping at large text sizes.

Offer the check even if the selected image is current or its update status is unknown, and for paused or orphaned containers. An orphaned container is one Unraid flags as detached from its template. None of these states qualifies for installation, but each permits the server-wide check when the shared conditions below hold. Keep Update All on the inventory only. Preserve the existing Update action for installing just the selected image and Confirm WebGUI Check for acknowledging manual verification of a previous uncertain installation.

A tap shows **Checking for updates…** and disables both entry points through completion. Navigating between screens preserves the same progress and result. Never start a check from navigation. A successful inventory reload updates all rows and the selected detail. If the selected ID disappears, show the “Container unavailable” warning and Back to Docker button in place of the actions. The list retains the result. Never pick another container by name.

## Existing operation and constraints

Use the saved connection’s [existing update check](funraid-docker-update-checks.md). One explicit tap sends the argument-free refreshDockerDigests operation with DOCKER:UPDATE_ANY. An acknowledgment triggers one fresh inventory read with DOCKER:READ_ANY. A normal refresh only reads cached status. The server may contact registries. The app never installs an image or initiates a retry as part of this check.

Allow a check only with a saved profile, nonempty loaded inventory, no inventory error or loading, no running check or pending Docker action and no open Update All sheet. That sheet covers reviewing the proposed installations, handling a stale review, running the approved updates and showing their results. Keep existing Start, Stop, Update and Update All locks while checking. Switching profiles clears old feedback, cancels local tracking and ignores late replies. The former server may still finish.

Use identical feedback on both screens. Keep “Update check finished” separate from image status because some results can remain Unknown. Retain the last inventory on failure. Show existing guidance for a rejected key or missing write access with Connection Settings, unsupported servers with a WebGUI alternative, server failure, an uncertain response that may still be running, and a completed check whose inventory reload failed. Keep stale-data recovery via Refresh Docker.

## Alternatives considered

The detail button runs the same check as the list. A per-image request is unavailable in the supported API. A cached read would not ask the server to check registries. Independent detail state could launch duplicate checks and leave the list showing stale results.

## Risks and mitigations

A global check can consume time and network capacity for many images. Explain scope before tapping, serialize against other Docker work and keep the existing timeouts. Reuse current credentials, permission recovery and sanitized diagnostics. No new dependencies, grants, persistence or automatic network traffic.

## Acceptance

Verify both navigation directions during one held check, no writes to images, duplicate-tap suppression, profile changes and a successful readback missing the exact selected ID. A different ID with the same name must leave the selected container unavailable. Cover denied, unsupported, stale, uncertain and successful responses with synthetic fixtures. Check long labels, spoken scope and disabled progress on iOS 26 and 27. Use only a read-only inventory sanity check against the isolated funraid-dev VM. Exercise the server-wide operation on the mock.
