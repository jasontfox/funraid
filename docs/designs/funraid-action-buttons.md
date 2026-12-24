# Action buttons across Funraid

## Why change the controls?

In Funraid 0.22.0 the Docker list shows Check for Updates as text with no button border or fill of its own. Give Check for Updates a bordered button, give Update a filled button and name the container on Stop. Use the [approved visual treatment](funraid-ui-improvements/actions.png) for the commands below. Update All and starting a check from detail belong to later increments. This release keeps iOS 26 support and preserves the actions, access checks and confirmations of the controls listed below.

## What people see

Keep the list check above the containers. On detail, put Update first when eligible, followed by Confirm WebGUI Check when required, Start when stopped, Open Web UI when available and Stop last when running. Include the displayed name in Update and Stop. Preserve the unavailable reasons for paused, orphaned, unknown and stale states. Leave row navigation, cached refresh, detail fields and empty states intact.

Use existing availability decisions unchanged. A paused container has suspended execution. An orphan is marked by Unraid as detached from its template. Unknown means the server supplied no usable value. Stale means a refresh failed and the last reading remains visible. Start requires Stopped and Stop requires Running. Update requires a known non-orphan with an available image update, image ID, primary name and Running or Stopped state. The primary name comes from the first server name. The displayed name is the existing row title, which uses the first usable name or “Unnamed container”. All three require a saved connection and a selected container matching the latest inventory returned without an error. Disable them while loading inventory, checking images or running or verifying another Docker action.

An uncertain update is one the app dispatched but could not verify, for example after a lost reply. When the app flags it for review, Update stays blocked until the person using Funraid verifies the result in Unraid’s WebGUI and acknowledges it through Confirm WebGUI Check. This acknowledgment neither checks registries nor installs an image. The separate WebGUI Array Operation link opens array management in a browser. Open Web UI opens the container’s own site.

| Appearance | Commands |
| --- | --- |
| Filled mauve with dark text | Update, Save Theme and the connection submit action, each in a separate group |
| Muted red fill, red outline and label | Stop container, Remove server and destructive array commands |
| Slate fill with light border and label | All other in-content commands including Check for Updates, Start, Confirm WebGUI Check, Open Web UI, array controls and WebGUI link, Refresh Theme, Report error, copy and email actions, Retry and recovery controls |

Apply the bordered style to existing in-content Retry, Refresh, Refresh Docker, Refresh Array Status and Connection Settings buttons in error or stale states, including Docker results. Keep destinations such as Back to Docker and ordinary navigation links native. Keep the compact branding footer links, toolbars, dialogs, sheet dismissal, swipe actions, menus and form fields native. Connection Settings in error content is an explicit recovery button. Do not add operations to read-only views.

## Interaction and accessibility

Use one shared presentation for the commands in the table. Each gets a full-width rounded surface, leading symbol and centered semibold verb. Use a magnifying glass for the server check. Reserve balanced space for the icon. At narrow widths or large text, wrap without truncation and stack icon above text when needed. Default to 48 points tall with at least 44 points of tappable height. Keep neighboring targets separate. Preserve button roles, hints and a single spoken label including the target. Hide decorative symbols from VoiceOver.

Darken the surface on press. Show a muted surface when disabled and keep existing availability explanations. For checking, connecting and saving, retain the footprint with a spinner and spoken progress while pending. Keep existing activity sheets and result messages for operations that already use them. Preserve each listed command’s existing disabled conditions. Never imply success from a tap.

## Trade-offs and checks

Tint alone still resembles informational text. A global style would also affect navigation and confirmations. Opt in at each command so styling cannot broaden which rows dispatch writes. Taller controls may require scrolling. Keep long labels legible and all actions reachable on a compact phone. Reuse the current data and callbacks without new requests, persisted values or access grants. A single tap must trigger only the selected command, once. Check normal and accessibility sizes, VoiceOver, disabled and busy states, permission recovery, cancel paths and unchanged Docker navigation using fixtures and iOS 26 and 27 simulators. On the funraid-dev Unraid test VM, open Docker, a container and Server Settings. Record the visible labels and enabled states against the reported data without submitting changes.

## Mock transport evidence

The loopback HTTPS smoke used the standalone mock with synthetic credentials and a temporary test certificate. Requests came from an HTTP client. App interaction checks require simulator evidence.

| Scenario | Observed result |
| --- | --- |
| Dashboard | Rejected key returned HTTP 401. The valid key produced one dashboard event with Mock Tower and a started array. |
| Docker update success | Two inventory reads returned the original ID. One update and the third inventory read returned the replacement ID. |
| Docker update forbidden | Two inventory reads returned the original ID. One update returned GraphQL `FORBIDDEN`. |
| Docker update disconnect | The mock disconnected on the only update request. The third inventory read returned the replacement ID. |
