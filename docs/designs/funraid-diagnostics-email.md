# Funraid diagnostics email

## Problem and goals

When Funraid fails to connect, load a screen, or complete a management action, the person managing the server can see an error but has to reconstruct what happened to ask for help. Funraid should let them review a concise report containing the app build, iOS version, and recent categorized failures, then email it to `funraid.dev@gmail.com`.

- Make **Diagnostics** available on the dashboard and on initial connection setup, even if Funraid has no saved server or has recorded no errors.
- Offer **Report error** after Funraid accepts a reportable failure. Keep the offer accessible after the error clears or the user navigates away, until the diagnostic history clears or the app process ends.
- Let the user see the exact generated report and decide whether to copy it or start an email. The user controls all edits and sending in their mail app.

Routine diagnostics require no server requests, new Unraid permissions, new dependencies, background delivery, or support backend. The feature does not export syslog or arbitrary app logs, inventory, or server state. The report covers failures Funraid can handle while running. Fatal termination by iOS or an app crash prevents the running app from offering a report at that moment. Fatal crash and hang summaries are deferred because iOS MetricKit can deliver them later, and delivery for an individual failure is not guaranteed. An empty report means that the app’s current in-memory history has no recorded handled errors.

## User experience

**Diagnostics** opens a review screen seeded from the current in-memory history. The screen displays the recipient and the full plain-text report, including a clear indication when no reportable errors have been recorded. The user can open this screen proactively to send a basic environment report. When the history contains at least one reportable failure, show one **Report error** action throughout the main navigation, including setup, the dashboard, and pushed detail screens. A system sheet or alert can temporarily cover the action. It becomes available again on dismissal if history still has a record. The action never opens a screen by itself.

Selecting **Report error** opens the same review screen, with the current history and the error entry if still retained. Clearing an existing error display on retry leaves the recent history and the report action available. Back or Cancel closes review without sending or consuming any history. An accepted write result and its existing recovery or verification controls retain their normal behavior. Opening diagnostics performs no retry or mutation.

Once review opens, the generated subject and report text stay fixed. New failures can appear in a new review, while a report already under review stays identical to the report available for copying or composing. Profile replacement or removal clears the history and invalidates an open review so it can no longer copy or hand off the previous report. A message already handed to an email composer or content already copied stays under the user's control.

### Email and copy

- When iOS MessageUI reports that the in-app mail composer can send mail, **Compose email** opens it with `funraid.dev@gmail.com` as the recipient, `Funraid diagnostics` as the subject, and the full reviewed text as plain text. The user can edit the recipient, subject, and body. Sending requires the user's action in the composer.
- If the in-app composer is unavailable, present **Copy report**, **Copy address**, and **Open email app**. Opening email uses a pre-addressed `mailto:` URI with the short subject. The reviewed body reaches the external app only if the user copies and pastes it. Keep the review and address visible if iOS cannot open an email app and explain how to use the copied text and address.
- **Copy report** and **Copy address** remain available with in-app mail. Copying happens only on an explicit tap and provides visible and accessible confirmation. Every composer outcome closes the composer and returns to the review. On cancellation, return quietly. The native composer's saved result means a draft was saved. Its sent result means the mail system queued a message. Use those outcomes for feedback and keep delivery unconfirmed. If composition fails, show a fixed message and leave the copy actions available.
- Use native navigation and Funraid's Catppuccin Mocha palette for the offer and review. Give the actions explicit VoiceOver names, make the report scrollable and legible at accessibility text sizes, and use text for status feedback. The iOS composer uses system styling. [Architecture and visual treatment](../architecture.md)

## Architecture

The app’s connection state owns a bounded error history. Feature reads and writes add categorized events when they publish a current failure. Diagnostics and Report error use the same builder to freeze a snapshot of the current history and approved app metadata. The review screen passes that snapshot to the iOS mail composer or to the clipboard on request. It checks the connection token before either handoff. Email composition and delivery belong to the device’s mail app.

## Error and report contract

### Recording decisions

Funraid keeps one bounded, process-local history alongside its connection state. This history follows the app’s in-memory connection token. The app changes the token when it saves a replacement connection or removes the current one. Completion from work started under an earlier token cannot add an error to the current history. Initial setup and profile-load failures can be recorded before there is a profile. An unsuccessful attempt to save a candidate connection leaves the current history intact. Successfully replacing or removing a profile starts a fresh history and prevents completion from old requests from repopulating it. A subsequent launch starts empty. Foreground and background transitions within the same process leave the history intact.

Record a failure at the point Funraid accepts the user-facing error or unconfirmed result. This preserves existing loading, retry, stale readings, and action verification and keeps the history tied to the state the user can act on.

| Surface | Record when |
| --- | --- |
| Startup and connection | Funraid accepts an error loading the saved profile, validating or verifying a submitted connection, or saving or removing the profile. Input validation before submission is ordinary form feedback. |
| Dashboard and array information | The current dashboard load or refresh accepts a failure, including when a last successful reading remains visible as stale. |
| Feature detail reads | A current read accepts a failure on Server Overview, Shares, Plugins, Virtual Machines, Docker, Storage Detail, Parity History, Notifications, Network and Services, Power, System Log, Boot Devices, Server Settings, or Remote Access. Use the committed error for each independently loaded section. |
| Management actions | The current action accepts a failed or unconfirmed result, including permission denials and failed verification, for Docker, notification moves, WebGUI theme changes, and array management. Existing availability guards, user cancellations, declined confirmations, and successful recovery are normal outcomes. |

A network or decoding failure in an internal retry or prerequisite is recorded only if Funraid commits a reportable failure. When a readback error is used solely to determine a write outcome, record the resulting write outcome once. A separate error state that the user can act on independently can be recorded as a read. Skip superseded or cancelled work, recovered retries, optional-field fallback that leaves a usable reading, empty results, and background failures that never commit a user-facing error. This keeps routine polling and compatibility handling from obscuring recent errors. [App state](../../Funraid/FunraidApp.swift) · [Connection view](../../Funraid/ConnectionView.swift) · [Dashboard](../../Funraid/DashboardView.swift) · [Feature load lifecycle](../../Funraid/FeatureLoad.swift)

Use separate operations for loading, verifying and saving a submitted connection, and removing it. Use a fixed read operation for the dashboard and for each detail screen or independent section in the table. Writes use separate operations for Docker Start, Stop, and Update, notification Archive and Mark Unread, WebGUI theme save, Array Stop, and each parity control. Use the typed cause for connection, storage, network, authentication, and permission failures. Use **Unexpected response** for a known response or decoding failure, **Action unconfirmed** for terminal verification uncertainty, and **Other** for remaining failures. Readback used only for a write does not change the operation label to a read. The implementation plan defines the mapping to existing result cases.

### Report contents

The report begins with its format version, Funraid app version and build, and numeric iOS version. Then it lists at most 20 recent distinct failure records, most recently seen first. Each record includes a fixed Funraid feature and operation label, a fixed failure category, elapsed minutes since its last occurrence at the time of review, and an occurrence count. Unknown errors map to a fixed **Other** category. Useful categories include connection input, local profile storage, unreachable, timeout, TLS trust, redirect, authentication, permissions, compatibility, unexpected response, and action unconfirmed.

Coalesce repeated entries with the same feature, operation, and category across the retained history. Update recency, move the entry to the front, and cap the displayed count and relative age. When a new distinct record fills the history, evict the least recently seen entry. Use a compact plain-text format with a 4 KiB cap on generated body bytes. If necessary, omit the oldest complete rows and add a fixed omission notice. [Existing typed client errors](../../Funraid/UnraidClient.swift)

Only approved field types enter the report builder. App and OS metadata come from local app or system values and are limited to bounded numeric version and build formats, with an **Unavailable** placeholder for values outside those formats. The builder excludes free-form error descriptions, server addresses, IPs, names and versions, profile identifiers, API keys, passwords, authentication headers, request or response strings, payloads, syslog, notifications and their identifiers, Docker names or identifiers, file paths, device identifiers, and other saved or server-provided content. Server-influenced text never passes through the report formatter, including text attached to a typed error. The history stays in memory and is never restored from disk.

## Alternatives and trade-offs

| Alternative | Trade-off |
| --- | --- |
| General-purpose log export with redaction | Free-form messages can contain credentials, internal addresses, or unique identifiers in unfamiliar forms. A structured report gives up raw troubleshooting detail and makes every exported field reviewable. |
| Begin with a `mailto:` link that embeds the entire report | It would fill more mail clients automatically, but exposes the body in a URL and depends on the receiving app's URI handling and length limits. Native composition and explicit paste keep the full report usable without a large URL. |
| Upload reports directly to a support endpoint | This would work without device email configuration but would require operating a service and governing delivery, storage, and retention. User-directed email meets the support need with the existing iOS flow. |
| Persist recent failures to recover them after relaunch | Persistent history would help after some restarts but would retain operational history beyond the live connection and complicate profile boundaries. It would still leave fatal termination coverage incomplete. |
| Show a blocking report prompt for each error | It makes the action conspicuous but interrupts troubleshooting and can stack on top of management flows. A durable inline action remains available without blocking normal recovery. |

## Risks and acceptance checks

Structured fields protect against exposing credentials or server content in freely formatted error strings. A generation check protects against an old request or report crossing a connection change. When iOS cannot compose email, the report and recipient remain available to copy.

- Verify startup, initial setup, and existing-profile failure paths, including save and removal failures, a dashboard refresh with stale data, each detail loader, and each affected write family. Check connection and feature failures that immediately recover, denied permissions, unknown typed failures, intentional cancellations, ignored stale generations, and an independently failing section. Verify that accepted failures produce an actionable offer and ordinary unavailability leaves its existing UI.
- Verify that a report without errors includes app version, build, and iOS version. Test ordering, repeat coalescing, eviction, saturation, empty history after relaunch, and the body size limit. Inject synthetic secrets, addresses, server values, identifiers, and descriptions through representative errors and confirm their absence in the report, pasteboard output, and composed payload. Compare the preview, copied body, and in-app prefilled body for exact equality.
- Exercise a newly committed error while review is open and a profile replacement or removal with review open. Ensure the snapshot remains stable within a generation and actions cannot export an invalidated snapshot.
- Test the available composer, cancellation, draft and failure outcomes, unavailable in-app composer, accepted and rejected external mail handoff, and explicit copy actions with substitutes for mail and pasteboard operations. Confirm the external URL contains only the fixed recipient and subject. No test should send actual support email.
- Run the shared Funraid Xcode scheme on the supported iOS target. Use the Unraid API mock or injected failures for automated checks. In an iPhone or simulator, confirm both entry points, persistent offers, accessible action names and status, compact widths, large Dynamic Type, and native review presentation in Mocha. [Feature verification patterns](../architecture.md#verification)

[Apple platform validation](funraid-diagnostics-email/platform-validation.md)
