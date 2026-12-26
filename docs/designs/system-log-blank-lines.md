# Announce blank System Log rows in VoiceOver

## Goals and non-goals

The [System Log view](../../Funraid/SystemLogView.swift) gives an empty row the accessibility label “Blank line”. A row containing only spaces or tabs receives a whitespace label, so someone navigating by VoiceOver can encounter a row with no meaningful name. Give all whitespace-only rows the existing label in 0.25.1. Preserve displayed text, row order, indentation, log parsing, privacy treatment and the empty-log message.

## Proposed behavior

Use Swift Character.isWhitespace on every character in a row when choosing its accessibility label. An empty string also satisfies this condition. Any non-whitespace character keeps the entire original row as the verbatim label, including surrounding whitespace. The visible row keeps its current empty-string placeholder. Do not modify the stored log.

## Alternatives and limits

Trimming the underlying line would discard indentation. Checking for a literal space would miss tabs and other whitespace. Testing the label condition directly avoids a second string and leaves the log untouched. A text-only check cannot establish what an assistive device actually speaks. Record physical receipt and VoiceOver feedback when available.

## Risks and checks

Check empty, spaces, tabs, mixed and Unicode whitespace, indented messages, punctuation and non-Latin text. Require both simulator suites and unchanged iOS 26 screenshots. The change doubles as the ordinary app PR for the [develop pilot](ci-pilot-delivery.md). Require a fresh candidate and verified reuse on its identical develop merge. Preserve the CI policy, build number settings and case inventory. Keep signing and publication on hold.
