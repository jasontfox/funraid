# UI improvements · Docker updates and action buttons

**Approved December 24, 2026.** Iteration started from v0.22.0. The [Docker update check](funraid-docker-update-checks.md) already runs from inventory.

[Open the full-size treatment](funraid-ui-improvements/actions.png)

![Docker list with two updates, Jellyfin detail, and check states](funraid-ui-improvements/actions.png)

## Approved treatment

Use the existing Mocha palette. Give commands a rounded button surface, a leading symbol and a centered verb. Keep status text plain and navigation rows recognizable by their chevrons. The container icons are placeholders. Retain actual icons and existing row metadata.

- **Filled mauve** highlights the primary action, such as Update All, Update Jellyfin or Save Theme. Use at most one per group.
- **Bordered slate** makes Check for Updates, Start, Retry and Open Web UI easy to spot. A magnifying glass distinguishes a server check from the toolbar’s ordinary refresh.
- **Red tint and explicit wording** identify disruptive actions such as Stop Jellyfin. Keep confirmations and separate these buttons from routine commands.
- **Busy and disabled** buttons retain their footprint. Show progress with a verb and spinner. Explain blocked actions nearby. Use a 48-point default height, at least a 44-point touch target, and expand vertically for wrapping. Keep icons clear of long labels. Provide VoiceOver labels with the target and spoken progress.

## Ordered increments

### 1. Make action buttons consistent across Funraid

Depends on visual approval and the instruction to iterate. Establish the shared treatment first so both Docker additions use it from the start.

Inventory in-content commands across all screens. Apply the treatment to Docker inventory and detail first, then cover settings, notifications, array and power controls, other management actions and error recovery. Include compact inline commands where space permits. Preserve native toolbar items, menus, swipe gestures, dialogs, pickers, toggles and navigation. Preserve each command’s existing permission checks and behavior.

**Complete when** every in-content command is accounted for, one tap triggers only its intended action, and disabled, pressed, busy and destructive states remain distinguishable. Compare Docker and representative non-Docker screens with the approved treatment at compact width and accessibility text sizes. Check long names, contrast, VoiceOver order and existing confirmations.

### 2. Update All from the Docker list

Depends on increment 1 and the existing [single-container update safeguards](funraid-docker-actions.md).

Show **Update All** above **Check for Updates** whenever any container reports **Needs Update**, including just one. Hide it when none do. Count eligible targets on the button. If some are blocked, show the total and explain exclusions, for example “3 updates available · 1 paused”. If none qualify, keep Update All visible and disabled with the reason. Unknown status alone never offers an update. Disable writes on stale data or while conflicting work runs.

One tap opens a review of the eligible names and exclusions. Warn that running services may be interrupted. Cancel sends nothing. On confirmation, process the approved targets one at a time. Revalidate identity and eligibility before each write, preserve WebGUI verification requirements, and never add newly discovered targets. Show progress such as “Updating Jellyfin · 1 of 2”. Verify each result through the existing readback path, including replacement IDs. Skip changed targets. Stop on uncertain outcomes, lost access or a connection change. Never retry automatically. Summarize verified updates, skips, failures, uncertain results and remaining work for the original server. Recompute the button from refreshed inventory.

**Complete when** zero, one, many, mixed and fully blocked cases render correctly. Verify cancellation, repeated taps, concurrent checks, changed targets, partial failure, lost responses and profile switches. Confirm each eligible approved target receives at most one update and blocked targets receive none.

### 3. Check for updates from container detail

Depends on increment 1 and coordination with the batch in increment 2. Place **Check for Updates** in Actions even for current or unknown image status. Keep “Checks all containers on this server.” visible before tapping. **Update Jellyfin** still installs only Jellyfin.

Use the same profile-scoped check as the list. One explicit tap runs the argument-free `refreshDockerDigests` once, then reloads the inventory after acknowledgment. Show progress and feedback on both screens. Keep the user on detail, update its status and use the existing unavailable view if the container disappears. Preserve Unknown, permission recovery, unsupported-server guidance and uncertain outcomes. Ordinary refresh remains a cached read. A check never installs anything.

**Complete when** navigation in either direction shares one in-flight check, duplicate taps and conflicting writes are blocked, and changes to other containers appear on return to the list. Verify unavailable containers, failed reload, denied access, timeouts and late responses after switching servers.

## Future verification and delivery

For each increment follow the [feature iteration plan](../feature-iteration-plan.md) through design and implementation-plan reviews, parallel implementation and testing, PR, merge and release before starting the next. Use the API mock for deterministic scenarios and simulator tests, then funraid-dev for real-server sanity checks. Keep evidence separate. Production requires explicit authorization. Verify each semantic release, signed build and internal TestFlight availability, and record physical-device feedback when available.
