# Stage 6 · Comprehension

## What this proposes

The Dashboard’s three groups—Server, Storage, and Apps—will become rounded, inset surfaces with tinted title bands, visible spacing, and row dividers. The treatment stays local to the Dashboard; each row’s content, navigation, and interaction remain as they are. The list keeps its current scrolling, refresh, loading, error, and accessibility behavior. Acceptance checks cover appearance, narrow layouts, Dynamic Type, VoiceOver, navigation, refresh states, and Storage’s expanded and warning states.

## How the existing system works, per this document

The Dashboard is a long grouped list. Its Server and Storage sections have small headings, while Docker, Shares, Plugins, and Virtual Machines have no heading. The list already supports native scrolling, navigation, disclosure, and pull to refresh; Attached drives expands in place and has complete, partial, empty, and unavailable presentations. The Dashboard also has a branded toolbar, loading and refresh states, a Diagnostics footer, and saved connection behavior.

## Findings

- **Major, resolved.** “Problem and scope” and “Acceptance” referred to an unspecified branding candidate and approved preview. The spec now identifies the baseline commit and links the approved image.
- **Nit, assigned to planning.** “Acceptance” calls for known fixture inputs and repeatable failure transitions. The plan will identify the local runner and fixture setup.
