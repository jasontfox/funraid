# Funraid Dashboard list islands

## Problem and scope

The Dashboard uses a long grouped list. Its small section headings give Server and Storage little visual separation, and the Docker, Shares, Plugins, and Virtual Machines group has no heading. A user scanning the Dashboard should be able to find the right group before reading individual rows.

The selected [Inset Banner preview](funraid-list-islands/inset-banner.png) (PNG) uses illustrative data and shows a shortened dashboard. The concept gives each group a rounded surface with an accent-tinted title band. Apply the treatment to the three Dashboard groups on top of branding commit `7047e7d`. Keep the styling local to the Dashboard. Destination screens keep their current layouts. The [shared architecture and UI patterns](../architecture.md#visual-treatment) govern native SwiftUI behavior and Catppuccin Mocha colors.

## Dashboard design

Show three islands in the current order. Each uses a consistent horizontal inset and a visible gap from its neighbors. The title sits inside the top of the rounded surface, in prominent, leading-aligned, bold accent text. A quiet rule separates the tinted band from the rows. The body uses the current Mocha surface and readable text, with subtle row dividers and a continuous outline around the group. The title belongs to the island and scrolls with it. Bold summary labels and regular-weight values reinforce the visual hierarchy. Preserve visible status text and its warning colors.

| Island | Existing contents in display order |
| --- | --- |
| Server | Name, Unraid version, Server Overview, Notifications, Network and Services, Remote Access, Power, System Log, Server Settings |
| Storage | Array status, conditional disk issue and detail rows, Parity check, Attached drives, Array Management, Storage Detail, Parity History, Boot Devices |
| Apps | Docker, Shares, Plugins, Virtual Machines |

Keep each existing row's label, icon where present, navigation destination, and interaction. Attached drives expands and collapses in place, with the expanded content visually inside Storage. Its current complete, partial, empty, and unavailable presentations remain available. The list retains native scrolling, navigation, disclosure, and pull to refresh. Keep the branded toolbar, Refresh and Connection settings controls, Diagnostics footer, initial loading indicator, and refresh error, stale reading, and Retry states in their current locations and roles. The styling uses the same Dashboard reading and refresh behavior, saved connection, and [API permissions](../../ARCHITECTURE.md#api-permissions).

## Acceptance

- On a healthy mock fixture (setup belongs in the implementation plan) with server name, version, array status, parity status, and attached drives, compare the Dashboard at default Dynamic Type to the selected Inset Banner preview. Verify the tinted band, strong heading hierarchy, inset rounded surfaces, spacing, and row dividers. Scroll through all three groups and the Diagnostics footer. Each heading scrolls with its own island, and the next island enters below a visible gap. The preview shows a subset of rows, so use the table above to check the complete order.
- On the same fixture at the smallest supported iPhone layout width, check title, label, value, and navigation text with a long server name and a multiword parity status. Confirm titles, labels and values wrap or grow without clipping or overlap. Activate the toolbar controls, disclosure and a navigation row to verify their targets.
- On the same narrow layout at a large accessibility Dynamic Type size, headings grow with text size, paired rows stack label above value, and the expanded attached drive list uses its existing stacked rows. With VoiceOver, Server, Storage, and Apps are headings, each summary row announces its label and value together, and the Attached drives control announces its state and exposes its contents in reading order.
- With the mock fixture, open a destination from each island, return to the Dashboard, exercise toolbar and pull-to-refresh, and open Connection settings and Diagnostics. Check an initial load, a refresh failure with a cached reading, and a failure before the first reading. Verify warning text, stale timestamp where available, and Retry through recovery. Check the Storage outline and bottom corners with Attached drives expanded and with disk warnings present.

## Alternatives considered

- **Floating Label** places headings outside the surface. The floating title sits across the top outline and creates a separate shape above the rows.
- **Editorial** emphasizes typography and rows across the page. A short rule beneath the title leaves the rest of the top edge plain, including when Storage expands.
- **Separate scrolling cards** offer full control over the shape. They would require reproducing the list’s refresh behavior, navigation affordances, disclosure and VoiceOver semantics.

## Risks and mitigations

The view reads the existing Dashboard state. Requests, authentication, permissions and data handling follow the current Dashboard paths.

- A header styled as a separate card or row can become detached when scrolling or receive the wrong VoiceOver role. Review the full scrolling list and verify heading navigation with VoiceOver.
- Conditional rows and disclosure expansion can leave gaps, extra separators, or misplaced corners. Verify continuity and the final row with Storage in both disclosure states and with conditional warnings visible.
- Stronger headings take more space, and long values can crowd labels on narrow phones. Allow row growth and use the existing accessibility layout. Review text, status colors, and focus on the tinted and untinted surfaces.
- A large attached-drive inventory can lengthen Storage and push Apps down. Preserve the collapsed-by-default disclosure and keep Apps and the Diagnostics footer reachable through the same list.
