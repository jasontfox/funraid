# Funraid Boot Devices

**Status** Approved

## Overview

Open **Boot Devices** under **Storage** to identify the reported flash or internal boot devices and check available filesystem space. An operator can confirm the reported boot medium and its available space while diagnosing a startup or update issue. [Concepts and live evidence](funraid-boot-devices/concepts_brief.md) · [Architecture](../architecture.md)

## Goals and Non-Goals

Show each returned boot-device type, reported slot state, filesystem and available capacity. The scope excludes SMART, health or mirror conclusions, active firmware boot order, and all backup, configuration or disk actions.

## User Experience

1. Open the screen to see rows labeled **USB flash** or **Internal boot device**. If more than one row is returned, add a one-based display ordinal to its title. Show Reported status, Filesystem, Filesystem total and Filesystem available as separate values. Unknown type uses Boot device. Show **Unknown** for missing status and **Unavailable** for missing filesystem or capacity. Use the Mocha palette and wrap values and stack labels above values at larger Dynamic Type sizes, with full combined VoiceOver labels.
2. An explicit empty list says **No boot devices reported**. Incomplete rows with usable identity remain visible beside **Some details are unavailable**. A missing or unusable list shows **Boot device details unavailable** and Retry.
3. The screen uses the saved HTTPS connection and Array read access. For a rejected key or missing grant, use Connection Settings to verify and save a replacement with Array and Vars to verify the connection, plus grants needed by the features they already use. The boot read itself requires Array. A failed refresh retains the last good display snapshot with its original fetch time below the error. [Key setup](../../README.md#run-on-an-iphone)

## Technical Plan

```graphql
query FunraidBootDevices { array { bootDevices { idx type status fsType fsSize fsFree } } }
```

The resolver uses `ARRAY:READ_ANY` on `array`. The v4.37.11 GraphQL resolver selects internal boot members when present, or the mounted USB flash device. [Tagged array mapping](https://github.com/unraid/api/blob/v4.37.11/api/src/core/modules/array/get-array-data.ts) Only select the list. Slot index is internal identity and sort order. Keep the first row per valid nonnegative index and tolerate missing values on usable rows. Map exact `BOOT` and `FLASH` to their named kinds, otherwise display Boot device. Keep a nonblank reported status code and filesystem as text without interpreting hardware health.

Use the numeric BigInt values in the existing storage capacity representation. Convert decimal KB to bytes and validate positive total and zero-through-total free space. Show total from a usable size even if free is unavailable. Label values per device. Never sum members.

Treat HTTP 401 or GraphQL UNAUTHENTICATED with a path under `array` or no path as key rejection before missing access. HTTP 403 reports missing Array read access. GraphQL FORBIDDEN or UNAUTHORIZED reports the same when the error has no path or starts with `array`. Other errors at the root or list invalidate that read. Indexed identity errors drop the row, field errors leave other fields visible, and unrelated errors do not mask the result. Reject nonempty lists with no usable rows and error-affected empty lists.

Use `FeatureLoad` to allow one load for the saved profile. It keeps the last successful display snapshot with its fetch time if a refresh fails. Changing the profile resets and cancels the load. The app advances a profile generation token on connection replacement or removal. The view observes that token and calls the loader on entry and after changes. It also calls the loader on toolbar, pull and Retry actions. Use `featureResponse` to share HTTPS status handling, timeout and redirect rejection. [FeatureLoad](../../Funraid/FeatureLoad.swift) · [UnraidClient](../../Funraid/UnraidClient.swift)

## Alternatives Considered

- `array.boot` would show only one device even with mirrored internal boot. Use `bootDevices` to match the server’s list.
- Embedding the list in Storage Detail would couple two independent reads. Keep a link beside Storage Detail and Parity History so the dashboard stays compact.
- Reading SMART for boot health can wake devices and the data may be unavailable on USB. Use the reported slot state and label it as such.

## Non-Functional Requirements

Keep iOS 26 and Unraid 7.4.0 as the minimum targets. The tagged v4.37.11 API has the required fields and grant, and the live test runs Unraid 7.4.1. Keep device display data in memory, request no serial numbers or device paths, and add no background polling or dependencies.

## Risks and Limits

Both live keys returned the USB flash device. Fixtures cover internal devices, permission denial and missing data. Internal boot members may share underlying space. Keep per-device numbers only and avoid describing the combined boot pool. The boot index can vary and stays out of display text.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/BootDevicesReading.swift` | Create | Add a Sendable snapshot with `rows: [BootDevice]`, `isPartial: Bool` and `fetchedAt: Date`. A row holds Int index, typed kind, optional String status and filesystem and optional reused [StorageCapacity](../../Funraid/StorageDetailReading.swift). Define permission and unavailable errors. |
| `Funraid/BootDevicesClient.swift` | Create | Add `UnraidClient.fetchBootDevices(for:)` using `featureResponse` and tolerant array, list, row and field decoding. Apply the [field mapping](#technical-plan) before sorting. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) and [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add `bootDevices: FeatureLoad<BootDevicesReading>` with optional async `bootDevicesReader` injection and a default of the shared client. Call `bootDevices.reset()` in `setProfile` to clear its snapshot, error and in-flight work. Add the Boot Devices link under Storage. |
| `Funraid/BootDevicesView.swift` | Create | Follow [Storage Detail](../../Funraid/StorageDetailView.swift) for the connection sheet and **Stale · Last updated** label. Use native labeled rows that wrap and stack as described in [User Experience](#user-experience). |
| `FunraidTests/BootDevicesTests.swift` | Create | Use `FixtureProtocol` for mapping and permission checks by intercepting requests with synthetic responses. Verify stale refresh and reset in the shared `FeatureLoad`. Use `HeldRefresh` for a response that finishes after the profile changes. [HeldRefresh](../../FunraidTests/ServerOverviewTests.swift) [Fixture protocol](../../FunraidTests/DockerClientTests.swift) |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register app and test sources and set version 0.13.0 build 13. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | Record feature scope and verification. |

### Checkpoints

1. Register API, model and tests. Verify the POST endpoint, saved key and named GraphQL operation and fields. Sort unordered internal members by index, retaining the first row for duplicate indices and dropping negative or missing indices. Accept a clean empty list and reject missing lists. Missing, malformed or error-affected fields preserve siblings and mark the result partial. Accept zero free, reject free above total, and reject totals exceeding Int64.max divided by 1,000. Test HTTP and GraphQL denial, key rejection and unrelated errors.
2. Wire loaders and view. Verify refresh failure preserves the previous snapshot and its timestamp and profile reset clears it. Compare the reported flash type, status, filesystem and capacity in simulator and live GraphQL. Match displayed type, status, filesystem and rounded decimal capacity with the same live device returned by GraphQL. Check the full labels at the largest Dynamic Type size.
3. Run the shared Funraid Xcode scheme on iOS 26.5 and 27.2 and verify the iPhone Release app’s signature, version 0.13.0 and build 13. [Repository release sequence](../../ARCHITECTURE.md#branches)
4. Publish the GitHub source release `v0.13.0` after the merge to main, compare the tag tree with the tested feature commit’s tree, and sync develop.

[Consolidated EGM review](reviews/funraid-boot-devices/consolidated_review_report.md)

### Verification results

- All 88 tests passed on iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.13.0 and build 13.
- On Unraid 7.4.1 the simulator matched the reported USB flash, DISK_OK slot state, vfat filesystem, and rounded total and available sizes. The labels retained full values at the largest Dynamic Type size.
- Both live keys could read the array. Fixtures covered separate internal boot members, partial and empty data, denial, and connection replacement during a refresh.
