# Update All on the Docker list

## Goal and existing behavior

Today an administrator opens each container separately to install its available image. Let them review and update eligible containers together on the saved server. Keep the existing server-wide Check for Updates button, which refreshes cached image status without installing anything. Pull to refresh reads inventory only. Checking from detail belongs to the next increment. Use the [approved button treatment](funraid-ui-improvements/actions.png).

## Review before installing

Show the mauve **Update All (N)** above Check for Updates when at least one row says Needs Update. N counts eligible installations. If none qualify, show disabled **Update All** without a zero count. Include the number needing updates and blocked reasons with counts, even when all are blocked. Hide the button for an empty list or when statuses are only Unknown or Up to date. Disable it during loading, after a failed inventory refresh, and while any Docker action or check is pending. Keep the last reading visible on failure. A partial inventory can offer only its known rows. Explain that missing rows cannot be included.

A container qualifies when Unraid reports an available update, Running or Stopped state, a known non-orphan status, a primary name (the normalized first server name) and an image ID. Exclude a container that needs verification after an earlier uncertain update. The person using Funraid must check the result in Unraid’s WebGUI and acknowledge that check in detail first. Explain paused, orphaned, incomplete and verification-blocked rows separately.

Tap to review a scrollable list of the approved candidates by displayed name and state, plus excluded names and reasons. Disambiguate duplicate names with their server IDs. Warn that services can be interrupted. **Cancel** or dismiss sends no request. **Update N Containers** (singular for one) starts once. If the inventory changed during review, require a fresh review without writing. A connection change clears the review.

## Execution and recovery

Run in the displayed order. Before each write, reload inventory and compare the exact server ID, primary name, state and image ID with the reviewed row. Skip changed, missing or newly ineligible rows. Never add new candidates or dispatch twice for one target. Use the existing single-container update operation, Docker read and update grants and saved connection. Verify the server acknowledgment against a fresh inventory. Success requires a complete acknowledgment with the same primary name, a changed image ID and a matching returned container ID, name and image in the new inventory. A replacement ID is valid. Never infer success from the acknowledgment alone.

Show **Updating Jellyfin · 1 of 2** with the actual name and position in a sheet that stays open during work. Block competing checks, refreshes and writes until completion. Continue after a verified success or a skipped row. Stop after a failed preflight read, rejected key, denied permission or unverified write. Keep existing WebGUI verification requirements for that last case. Never retry automatically. Show a final row for every candidate with its result and reason, including unattempted rows. Retain exclusions, give permission or refresh guidance and allow Done. Recompute the list from the latest reading. No automatic action follows dismissal.

Keep work scoped to the saved connection. On switching servers, cancel local tracking, clear old feedback and ignore late replies. A request already sent may finish on the former server. App termination can interrupt the sequence. Do not persist or resume the queue. After an interruption verify server state in the WebGUI before starting again.

## Trade-offs and acceptance

Parallel updates could interrupt several services at once and overwrite each other’s inventory checks. Serial execution costs two inventory reads and one write per attempted update. Reusing single-update verification bounds concurrency and avoids a new server capability. Reviewing explicit names prevents a changing list from expanding consent. Keep names and IDs out of diagnostics. No new credentials or dependencies.

Verify empty, single, mixed, all-blocked, partial and stale lists. Test cancellation, duplicate taps, changed targets, replacement IDs, failures midway, lost replies, profile changes and conflicting actions using mock data. Check iOS 26 and 27, long labels, VoiceOver targets and accessibility text sizes. Confirm live availability with read-only funraid-dev queries. If Docker remains unavailable there, record the error and use disposable fixtures for updates. No live installations.
