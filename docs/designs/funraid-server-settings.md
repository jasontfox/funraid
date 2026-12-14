# Funraid Server Settings

**Status** Approved

## Overview

An operator checking registration or the configured time zone currently needs the WebGUI. Add **Server Settings** under **Server** for license details, time zone and synchronization configuration. Include the API roles of the saved key. [Concepts and live probe](funraid-server-settings/concepts_brief.md) · [Architecture](../architecture.md)

## Goals and Non-Goals

Show selected read-only facts about the current connection and server. Exclude editing settings or licenses, WebGUI user inventory, managing Unraid.net accounts, collecting secret fields, running OS update checks or deriving update eligibility from release numbers or license dates.

## User Experience

1. Open **Server Settings**. Show **License**, **Date & time** and **API roles**. Missing values read **Unavailable**. A clean `registration: null` result displays **No registration details reported**, and a clean empty role list displays **No API roles reported**. Under the roles, show **API keys can have additional permissions besides their roles.**
2. If one section cannot load, keep the others visible. Permission and rejected-key errors link to the existing Connection Settings. An Unraid administrator can create a replacement key with the missing grant and all grants required by the features in use. Include Vars and Array for connection verification. Other failures offer Retry for the affected section.
3. Each section retains its previous snapshot on a failed refresh and shows **Stale · Last updated** with the last successful fetch time. Labels wrap or stack for larger Dynamic Type, and VoiceOver reads each label and value. [Connection setup](../../README.md#run-on-an-iphone)

## Technical Plan

```graphql
query FunraidRegistration { registration { type state expiration updateExpiration } }
query FunraidTimeSettings { systemTime { timeZone useNtp } }
query FunraidAPIRoles { me { roles } }
```

| Section | Grant | Display |
| --- | --- | --- |
| License | `REGISTRATION:READ_ANY` | Trim plan and state strings. Map known plan enums to Basic, Plus, Pro, Starter, Unleashed, Lifetime, Trial, and Invalid. Keep other nonblank strings as reported and treat blank or malformed values as unavailable. States `BASIC`, `PLUS`, `PRO`, `STARTER`, `UNLEASHED` and `LIFETIME` show Registered, `TRIAL` shows Trial, and `EEXPIRED` shows Expired. Display other nonblank state codes as reported. Expiration and update expiration are optional millisecond strings. Accept decimal digits and positive values through 253402300799999, with zero and absence meaning unavailable. Use localized date labels in UTC for consistency. Display the dates under License expiration and Update coverage ends. A clean explicit null is unreported, while an omitted, malformed or error-affected object is unavailable. |
| Date & time | `VARS:READ_ANY` | Display the reported effective time zone and allow it to wrap. Show **Time synchronization**, Enabled or Disabled, for the typed Boolean. These are reported effective settings. Add the footer **Unraid may supply defaults for time settings.** The flag describes enablement. |
| API roles | `ME:READ_ANY` | Use only the returned role names. Trim surrounding whitespace. Map ADMIN, CONNECT, GUEST and VIEWER to Admin, Connect, Guest and Viewer. Keep nonblank future role names as reported. Remove exact duplicates after mapping. Sort by localized standard compare with raw-string order as a tie breaker. Do not request the user’s name, permissions, keys, or IDs. |

Give each section its own `FeatureLoad` to coalesce requests, retain its last successful snapshot after failure, and clear and cancel the load on profile change. The shared `featureResponse` sends the saved key to its HTTPS origin, handles HTTP status, and decodes GraphQL envelopes for HTTP 200 or 400. Only HTTP 200 may supply usable data. Decode individual fields tolerantly. [FeatureLoad](../../Funraid/FeatureLoad.swift) · [UnraidClient](../../Funraid/UnraidClient.swift) A denial may null an entire GraphQL operation, so call the operations separately. Treat missing or malformed core fields as unavailable when nothing usable remains. For license, a usable plan, state or valid date can support a partial reading. Time settings require at least one valid field. Apply indexed role errors before filtering. Preserve known siblings. Mark a row partial when a required display value is missing, blank, malformed or error-affected. For example, a malformed time synchronization flag leaves the zone visible, and a malformed role leaves remaining roles visible. Missing, null or zero optional dates show Unavailable without setting partial. An error-affected or malformed date shows Unavailable and sets partial. Show **Some details are unavailable** for a partial section.

HTTP 401 or relevant UNAUTHENTICATED takes precedence over permission failures. HTTP 403 or relevant FORBIDDEN or UNAUTHORIZED reports the corresponding grant. Relevant GraphQL paths begin with that operation’s root or have no path. For example, a nonauthorization error at `me.roles[1]` drops only the second role, and an error at `me` makes the roles section unavailable. A path beginning with another root does not affect the current data. An error without a path applies at the root. Start a full refresh concurrently; per-section Retry reads that section only. Capture the profile generation for a grouped refresh. Each child confirms that token still matches before reading, and the feature holder invalidates late responses after profile replacement or removal.

## Alternatives Considered

- Use `settings.unified.values` for a broader settings browser. That JSON shape cannot select only the fields needed, and the current task needs a small scoped summary. Use `systemTime` for its typed fields.
- Use `me` as a Users browser. That resolver reports only the current request actor. Name its role section for the saved API connection.
- Fetch a public release feed to infer updates. That feed would not represent the server’s license eligibility or release channel. The tagged API supplies no equivalent typed check.

## Non-Functional Requirements

Keep current iOS 26 and Unraid 7.4.0 targets using the tagged v4.37.11 schema and shared trusted HTTPS. Keep only short display snapshots in memory with no background refresh or new dependencies.

## Risks and Limits

The time synchronization flag may come from server defaults. Display the returned configuration and avoid a sync-health conclusion. License coverage dates may be absent and cannot establish that any update is available. Both keys can read License and Time on the live server. This host verifies a live permission denial and recovery for API roles. Use fixtures for optional date boundaries, missing license and other denied sections.

## Detailed Implementation Plan

| File | Action | Work |
| --- | --- | --- |
| `Funraid/ServerSettingsReading.swift` | Create | Define `ServerSettingsGroup` with license, time and roles cases, plus group-specific grant and display name. Define `ServerSettingsReading` with content cases license (optional summary with optional String plan and state and optional Date expiration and updateExpiration), time (optional zone and synchronization Boolean), and roles (array of display Strings), plus `isPartial: Bool` and `fetchedAt: Date`. Use a group-specific permission error for a missing grant and unavailable for unusable data or unexpected response status. |
| `Funraid/ServerSettingsClient.swift` | Create | Add `readServerSettings(_:for:)` using the group’s fixed query and shared transport. Decode independently by group. Apply the exact [field mapping](#technical-plan). Track an explicit null registration separately from a missing or malformed field. |
| [FunraidApp.swift](../../Funraid/FunraidApp.swift) | Modify | Inject `serverSettingsReader: (@Sendable (ServerSettingsGroup, ServerProfile) async throws -> ServerSettingsReading)?` with the shared client default. Store one `FeatureLoad<ServerSettingsReading>` per group in a dictionary keyed by `ServerSettingsGroup`. A reader returns content matching the requested group. Reset all three in `setProfile`. Generalize the existing private Network and Services generation guard so its checks apply to Server Settings too. Run all sections concurrently in a task group for a full refresh and invoke a single holder on Retry. Each grouped child checks the saved profile generation before starting. |
| [DashboardView.swift](../../Funraid/DashboardView.swift) | Modify | Add Server Settings to the Server section. |
| `Funraid/ServerSettingsView.swift` | Create | Follow [NetworkServicesView](../../Funraid/NetworkServicesView.swift) for independent sections with progress, current or partial readings, error and stale timestamp. Show an empty or unreported result only after a successful read. Use the shared `ConnectionView` sheet for key failures, and wrap labeled values into a combined accessibility element at large sizes. Load on entry or when the saved profile generation changes. Pull or toolbar refresh loads all sections. Disable full refresh while any section loads. A local Retry loads only its section. |
| `FunraidTests/ServerSettingsTests.swift` | Create | Reuse `FixtureProtocol` for the exact named requests and `HeldRefresh` for a late result following profile replacement. [Request fixtures](../../FunraidTests/DockerClientTests.swift) · [Held refresh](../../FunraidTests/ServerOverviewTests.swift) |
| [Xcode project](../../Funraid.xcodeproj/project.pbxproj) | Modify | Register app and test source files. Update version to 0.14.0, build 14. |
| [README](../../README.md) and [roadmap](../feature-iteration-plan.md) | Modify | README lists the three sections and grants. Roadmap links verification with live results and unsupported user inventory and OS checks. |

### Checkpoints

1. Register the model, client and test sources in Xcode, then build the model and independently test the client. Confirm each operation posts only its defined selection to the saved endpoint with the shared key. Verify clean `registration:null` produces an unreported section. Missing or malformed registration is unavailable. Nonzero valid millisecond strings become dates; null, omitted and zero dates show Unavailable without partial status. Invalid or error-affected dates set partial. Assert the highest accepted millisecond date and reject one millisecond beyond it. Check the format uses UTC, role normalization and ordering, state labels, clean empty roles, malformed fields and path scope. Verify HTTP 401 and 403, HTTP 400 typed auth errors without data, pathless and indexed GraphQL failures, unrelated roots and UNAUTHENTICATED winning over a concurrent denial.
2. Build the view and run fixtures for one denied group alongside two authorized sections. A denial preserves the other two groups. If the denied group previously succeeded, its snapshot and timestamp remain with the error. Retry reads only that group. After profile replacement, clear all three holders and ignore the held prior reply.
3. Run the shared Xcode scheme on iOS 26.5 and 27.2 through SSH. On the simulator compare the reported plan and state, optional date availability, zone and NTP/PTP flag, and API roles against live Unraid 7.4.1. With the limited key, verify License and Date & time load beside the Roles permission error. Replace with the development key and verify roles load. At the largest Dynamic Type size confirm that each visible label includes its entire value and the native list scrolls. Verify the iPhone Release app’s code signature, 0.14.0 and build 14.
4. Follow the [GitFlow release sequence](../../ARCHITECTURE.md#branches), merge the feature into develop and the release into main, publish the GitHub source release with annotated tag `v0.14.0`, confirm its tree matches the tested feature commit and sync main into develop.

[Consolidated EGM review](reviews/funraid-server-settings/consolidated_review_report.md)

### Verification results

- All 95 tests passed on iOS 26.5 and iOS 27.2. The signed iPhone Release build reported version 0.14.0 and build 14.
- On Unraid 7.4.1 the simulator matched Basic and Registered, unavailable date fields, the reported time zone and enabled synchronization setting, and the reported Viewer role. Full labels remained accessible at the largest Dynamic Type size.
- The live limited key loaded License and Date & time while API roles showed the ME grant error. Replacing the key through Connection Settings recovered the role and the other sections refreshed. Fixtured inputs covered expiry and partial states the test server did not report.
