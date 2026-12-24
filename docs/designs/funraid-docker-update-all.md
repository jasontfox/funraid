# Update All on the Docker list

## Goal and existing behavior

Today an administrator opens each container separately to install its available image. Let them review and update eligible containers together on the saved server. Keep the existing server-wide Check for Updates button, which refreshes cached image status without installing anything. Pull to refresh reads inventory only. Checking from detail belongs to the next increment. Use the [approved button treatment](funraid-ui-improvements/actions.png).

## Review before installing

Show the mauve **Update All (N)** above Check for Updates when at least one row says Needs Update. N counts eligible installations. If none qualify, show disabled **Update All** without a zero count. Show a separate total of all Needs Update rows, including blocked rows, and counts by exclusion reason. For three updates with one paused row, show “3 updates available · 1 paused” and “Update All (2)”. Hide the button for an empty list or when statuses are only Unknown or Up to date. Disable it during loading, after a failed inventory refresh, and while any Docker action or check is pending. Keep the last reading visible on failure. A partial inventory can offer only its known rows. Explain that missing rows cannot be included.

A container qualifies when Unraid reports an available update, Running or Stopped state, a known non-orphan status, a primary name (the normalized first server name) and an image ID. Exclude a container that needs verification after an earlier uncertain update. The person using Funraid must check the result in Unraid’s WebGUI and acknowledge that check in detail first.

For each exclusion give the first applicable reason, in order. Show “Verify in WebGUI” for a previous uncertain update matching the ID or primary name. Show “Paused” for paused execution, “Orphaned” when Unraid marks the container orphaned and “Incomplete details” for any other missing requirement. Eligibility requires isOrphaned explicitly false. Remove one leading slash from the first server name before checking for blank values. Exclude rows with empty or whitespace-only names or image IDs. Preserve all other whitespace for exact comparison.

Tap to review a scrollable list of the approved candidates by displayed name and state, plus excluded names and reasons. Disambiguate duplicate names with their server IDs. Warn that services can be interrupted. **Cancel** or dismiss sends no request. **Update N Containers** (singular for one) starts once. If the inventory changed during review, require a fresh review without writing. A connection change clears the review.

## Execution and recovery

Run in the displayed order. Before each write, reload inventory and compare the exact server ID, primary name, state and image ID with the reviewed row. Skip changed, missing or newly ineligible rows. Never add new candidates or dispatch twice for one target. Use the existing single-container update operation, Docker read and update grants and saved connection. Verify the server acknowledgment against a fresh inventory. Success requires a complete acknowledgment with the same primary name, a changed image ID and a matching returned container ID, name and image in the new inventory.

Use the [existing update contract](funraid-docker-actions.md). Send the reviewed ID once to updateContainer with DOCKER:UPDATE_ANY and use DOCKER:READ_ANY for both inventory reads. The response must have no GraphQL errors, a known runtime state and nonblank id, first normalized name and imageId. Match the returned name to the reviewed primary name. The returned ID may differ from the reviewed ID because the server recreates containers. Only a fresh row matching all three returned identity and image fields confirms installation.

A rejected key means authentication failed. Denial means the server refused read or update access. Treat any other failure to verify after dispatch as uncertain, including lost replies. Confirm WebGUI Check in detail clears the matching in-memory block after manual verification, without installing anything. Never infer success from the acknowledgment alone.

Show **Updating Jellyfin · 1 of 2** with the actual name and position in a sheet that stays open during work. Block competing checks, refreshes and writes until completion. Continue after a verified success or a skipped row. Stop after a failed preflight read, rejected key, denied permission or unverified write. Keep existing WebGUI verification requirements for that last case. Never retry automatically.

Show a final row for every candidate with its result and reason, including unattempted rows. Retain exclusions, give permission or refresh guidance and allow Done. Recompute the list from the latest reading. No automatic action follows dismissal.

Keep work scoped to the saved connection. On switching servers, cancel local tracking, clear old feedback and ignore late replies. A request already sent may finish on the former server. Discard the queue on termination. The app cannot detect or resume it after relaunch.

Warn during review that if the app closes mid-update, the person running the batch should verify results in the WebGUI before another attempt.

## Alternatives considered

Choose one explicit review and serial updates so the user approves a fixed set once and each write has its own verification. Reject parallel execution because it could interrupt several services at once and let competing inventory reads invalidate verification. Reject immediate one-tap installation because it hides exclusions and service interruptions. Reject a single-container-only design because it leaves the user unable to act from the list and requires repeated navigation and confirmation for each image.

## Risks and mitigations

Serial execution costs two inventory reads and one write per attempted update. Reusing single-update verification bounds concurrency and avoids a new server capability. Freeze the reviewed targets and recheck each identity before dispatch so newly available updates stay outside the batch. Keep names and IDs out of diagnostics. No new credentials or dependencies. See Execution and recovery for stopping on lost replies, isolating connection changes and warning about manual checks after termination.

## Acceptance checks

Verify empty, single, mixed, all-blocked, partial and stale lists. Test cancellation, duplicate taps, changed targets, replacement IDs, failures midway, lost replies, profile changes and conflicting actions using mock data. Check iOS 26 and 27, long labels, VoiceOver targets and accessibility text sizes. Confirm live availability with read-only queries on the isolated funraid-dev Unraid VM. If Docker remains unavailable there, record the error and use synthetic Docker inventory and mutation replies from the test suite for updates. No live installations.

## Verification

All 44 Docker tests and all 218 tests in the full suite passed on both iOS 26.5 and iOS 27.2 simulators. The iOS 26.5 mock-server smoke test passed at standard text size and Accessibility Medium. The review showed one eligible container and a paused exclusion. Cancel sent no writes. Confirm sent exactly one update, verified the replacement, and retained the paused exclusion in the results. VoiceOver speech remains unverified.

A read-only inventory query on the isolated funraid-dev VM still returned a Docker socket error. No live update was attempted.
