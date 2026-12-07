# Funraid Virtual Machines

- **Author** @jasontfox
- **Status** Approved

## Overview

Add a read-only **Virtual Machines** inventory for the saved server. List both active and inactive guests and show their reported power state. [Concepts brief and live evidence](funraid-vms/concepts_brief.md)

## The Problem

The current dashboard identifies the server and its storage and Docker state. Users must open Unraid’s web interface to see which VMs exist and whether they are running.

## Goals

- Show each guest’s name and power state. Use the ID Unraid returns for that guest to identify its row.
- Use the saved key and the standard refresh and permission-recovery controls.
- Distinguish a clean empty list from an explicit failure to read the list or denied access.

## Non-Goals

Guest actions, settings, resource usage, autostart, console access, and automatic polling are later work.

## Critical User Journeys

1. Open **Virtual Machines**. Read each guest’s name and status. Pull down or tap **Refresh Virtual Machines** to obtain a new snapshot.
2. If the key lacks VM read access, open **Connection Settings** and save a replacement key. On success the screen reloads. The other sections can still use the limited key until it is replaced.
3. When the VM service cannot return a list, check Unraid’s VM Manager from the web interface and try again. After a failed refresh, the prior list remains visible with its last update time.

## Technical Plan

Use the existing authenticated POST and request the fields defined in the Unraid 7.4.0 compatibility schema on entry, on manual refresh, and after a successful profile change while the view is visible.

```graphql
query FunraidVirtualMachines { vms { domains { id name state } } }
```

| Input | Display mapping |
| --- | --- |
| `id` and `name` | Use the nonblank returned ID as row identity and skip duplicate IDs after the first valid row. Use a nonblank returned name or **Unnamed VM**. Mark the inventory partial when a row or detail is missing. Sort by localized name; compare IDs when names sort equally. |
| `state` | Map RUNNING to **Running**, IDLE to **Waiting for resources** (Unraid maps libvirt’s blocked state to IDLE), PAUSED to **Paused**, SHUTDOWN to **Shutting down**, SHUTOFF to **Stopped**, CRASHED to **Crashed**, and PMSUSPENDED to **Suspended**. Map NOSTATE, unrecognized, absent, or malformed values to **Unknown**. [libvirt state reference](https://libvirt.org/html/libvirt-libvirt-domain.html#virDomainState) |
| Clean empty list | Show **No virtual machines reported**. |
| Missing group or domains, or error on the group/list | Show **VM inventory unavailable**, with **Retry** and a short message pointing to **Settings → VM Manager** in Unraid. A stopped manager and a service problem can both hide the list. |
| Unusable rows | If Unraid returns a list with at least one usable row, keep that row and show **Some VM details are unavailable**. A nonempty list with no usable IDs is a load failure. |

Decode malformed scalar values independently so an invalid name or state does not discard a guest with a usable ID. A path on the `vms` or `vms.domains` ancestor makes the inventory unavailable. Apply a row or field path to the affected original entry or value. A GraphQL error without a path applies to the full response. A path ending at a row or a row field affects only that value when the API still returns the list.

HTTP 403 and a GraphQL `FORBIDDEN` or `UNAUTHORIZED` with no path or a path starting with `vms` show **Virtual Machines read permission required**. HTTP 401 or `UNAUTHENTICATED` shows **Unraid rejected the saved API key**. In either case provide **Connection Settings**. Create a replacement key in **Settings → Management Access → API Keys** with `VMS:READ_ANY` and the existing read grants. Keep the existing connection, timeout, certificate, and redirect messages.

Use a compact Catppuccin Mocha list with the guest name above its status. Long names wrap and both name and status are accessible.

Keep a previous snapshot visible and mark it stale with its fetch time after a refresh failure. Allow one load per feature at a time. On profile save or removal, change the in-memory identifier for the current connection, cancel the old load, and clear its result. Accept a reply only for the current identifier. [Shared architecture](../architecture.md)

## Alternatives Considered

- Using the existing dashboard would refresh extra data every time it loads and introduce VM permission feedback there. A dedicated screen keeps the read and its errors local.
- Adding a services query would require separate permissions and does not provide a verified VM service flag. Use the domains response and give the same guidance for unavailable data.
- Combining guest power controls with the first release would require a write-capable key and test transitions on a suitable guest. Keep that work as a later feature.

## Non-Functional Requirements

Use the existing origin, key, timeout, and redirect rejection. Hold snapshots in memory. Support iOS 26 and Unraid 7.4.0 or later. The selected fields appear in the tagged v4.37.11 schema used for minimum-version compatibility. The live host runs 7.4.1. Keep raw payloads, credentials, VM names, and IDs out of repository evidence.

## Risks and Limits

Unraid’s VM resolver can fail the complete list when an individual lookup fails. Preserve individual rows only when the response includes a list. The development server supplied a stopped guest and the limited key supplied a real permission error. Cover running and other states, missing or empty groups, malformed entries, rejected key, and unavailable VM Manager with fixtures. Leave the live guest state and server settings intact.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/VirtualMachinesReading.swift` | Create | Define rows, localized power status, partial flag, last fetch time, and feature errors. |
| [UnraidClient.swift](../../Funraid/UnraidClient.swift) | Modify | Add the named operation and map the nullable VM group with the existing decoder that can drop a malformed value without dropping its siblings. Match error paths to the original row index before sorting. |
| `Funraid/FeatureLoad.swift` | Create | Extract the single in-flight load, reading, stale error, and generation invalidation already used by Docker, Server Overview, Shares, and Plugins. The holder accepts an async read and a profile. It clears on profile replacement and ignores a cancelled or outdated task. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Use the shared holder for Docker, Server Overview, Shares, Plugins, and Virtual Machines. Preserve the existing read accessors, refresh methods, the ability to pass a test fetch closure, and the Docker icon cache reset. Reset each holder at the existing profile-save and removal boundary. Keep the core dashboard’s own refresh flow because it also verifies candidate connections. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add the Virtual Machines link below Plugins. |
| `Funraid/VirtualMachinesView.swift` | Create | Show the compact inventory, preserved snapshot, permissions, service unavailable state, retry, and manual refresh. Reload with `.task(id: state.generation)` after entry or profile change. |
| `FunraidTests/VirtualMachinesTests.swift` | Create | Use the shared request fixture for the named query, key, row mapping, GraphQL permissions, empty and unavailable lists. Verify sharing and invalidation of refreshes through the Plugins regression suite and test a VM profile-replacement case with the injectable reader. |
| [DockerClientTests.swift](../../FunraidTests/DockerClientTests.swift) | Modify | Test the Dashboard-state Docker loader and icon reset with an injected reader. |
| [Architecture](../architecture.md) | Modify | Name the reusable detail-feature load holder and its lifecycle. |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Add the app and test files to their targets and set 0.6.0, build 6. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Record the shipped capability, VM read access, and live and fixture verification. |

### Shared load contract

Create an `@MainActor @Observable` class `FeatureLoad<Reading: Sendable>`. Its initializer takes an `@Sendable` asynchronous throwing fetch closure from a `ServerProfile` to `Reading`. It exposes `reading`, `error` as an optional Swift error, `isLoading`, `refresh(for:)`, and `reset()`. The holder owns its task and a revision changed by reset. An overlapping refresh awaits the same task. A canceled or old-revision task cannot write the new snapshot, error, or task slot. Failed reads preserve the last successful value and successful reads clear the error.

`FunraidState` owns one holder per detail feature. Existing computed reading, error, and loading properties access the corresponding observable holder state. Existing refresh methods pass the current profile. The dashboard generation still controls view entry and profile changes. `setProfile` changes that generation, resets all holders, and clears the icon cache before publishing the new profile.

### Checkpoints

1. Add the VM model and client to the app target and register client fixture tests. Use the saved origin and key. Check all state values, future and malformed states, invalid, missing and duplicate IDs, blank names, sorting, and original-index field errors. A clean empty array succeeds. Missing/null group or list, pathless unclassified errors, and errors on the VM group or domains list show the unavailable state. A row or field error leaves usable siblings. Test HTTP 403, pathless and VM-scoped GraphQL denials, the live FORBIDDEN path, HTTP 401, and GraphQL UNAUTHENTICATED.
2. Register the holder and migrate the detail loaders. Run the existing suites and state fixtures. Confirm one reader call for overlapping refreshes, failure retains the prior reading, saving a new profile clears it, and a canceled old result cannot replace the new one. Exercise the Docker loader and icon cache at that boundary.
3. Add the VM view and dashboard link. Run the full shared scheme on iOS 26.5 and 27.2. Use a live limited-key profile and verify the dashboard remains accessible, VM access is denied, and a saved replacement makes the stopped guest visible. Check manual refresh and accessible wrapping, and verify version and build in the signed device artifact.

[Consolidated EGM review](reviews/funraid-vms/consolidated_review_report.md)

### Verification results

- All 48 tests passed on iOS 26.5 and 27.2. Coverage included the server’s state values, malformed and partial data, empty and unavailable responses, rejected keys, stale readings, late results, and the Docker icon reset boundary.
- On Unraid 7.4.1, the limited key loaded the dashboard and saw the VM permission message. Saving the development key from that message reopened the inventory and displayed the same stopped guest as the direct API probe. Running guests and a failed VM Manager were fixture cases.
- The signed iOS Release build verified as 0.6.0, build 6.
