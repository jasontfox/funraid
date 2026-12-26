# Announce blank System Log rows in VoiceOver

## Problem statement

The [System Log view](../../Funraid/SystemLogView.swift) gives an empty row the accessibility label “Blank line”. A row containing only spaces or tabs receives a whitespace label.

## Goals and non-goals

Give all whitespace-only rows the existing label in 0.25.1. Preserve displayed text, row order, indentation, log parsing, privacy treatment and the empty-log message.

## Proposed architecture

Use Swift Character.isWhitespace on every character in a row when choosing its accessibility label. An empty string also satisfies this condition. Any non-whitespace character keeps the entire original row as the verbatim label, including surrounding whitespace. The visible row keeps its current single-space placeholder for empty strings. Do not modify the stored log.

## Alternatives considered

Trimming the underlying line would discard indentation. Checking for a literal space would miss tabs and other whitespace. Testing the label condition directly avoids a second string and leaves the log untouched. A text-only check cannot establish what an assistive device actually speaks. When a tester has the build on an iPhone, record receipt separately from whether VoiceOver announces “Blank line” and still reads indented messages.

## Risks and mitigations

Evaluate the view’s actual accessibilityLabel argument in a temporary SwiftUI check on the Mac. Require Text("Blank line") for empty, spaces, tabs, mixed whitespace and a nonbreaking space. Require Text(verbatim: line) with the original content for indented messages, punctuation and non-Latin text. This checks the view expression separately from the parser tests. Require all [expected cases](ci-baseline-cases.json) to pass on iOS 26 and 27, including the targeted iOS 26 suite. Compare both iOS 26 action button PNGs byte for byte with the [baseline](ci-baseline-results.md). These screenshots check unrelated UI regressions and cannot verify spoken labels. Follow the [develop pilot procedure](ci-pilot-delivery.md) for delivery.

## Detailed Implementation Plan

### Prepare the app and independent checks

The builder edits only three files. In Funraid/SystemLogView.swift replace line.isEmpty only inside the row’s accessibilityLabel with `line.allSatisfy(\.isWhitespace)`. Leave the visible Text expression unchanged. Set both MARKETING_VERSION values in Funraid.xcodeproj/project.pbxproj to 0.25.1. Leave CURRENT_PROJECT_VERSION unchanged. Create release-notes/0.25.1.md containing the following single paragraph with one final LF.

> With VoiceOver on, open System Log and move through the rows. Empty rows and rows containing only spaces or tabs should be announced as “Blank line”. Check that indented messages still read in full and the displayed log is unchanged.

In parallel the tester prepares a temporary script outside the repository. Once the builder pushes the verified commit, extract the single accessibilityLabel argument containing “Blank line” from the committed Swift file. Insert it verbatim as the body of func label(_ line: String) -> Text in a script importing SwiftUI. Run it via direct SSH to macbook with DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer and xcrun swift. Use precondition checks for equality with the expected Text values above. Use the eight inputs `""`, `"   "`, `"\t"`, `" \t "`, `"\u{00A0}"`, `"  message  "`, `"!"` and `"日志"`. Require exit zero. Verify the diff preserves the visible expression. Remove temporary files.

### Verify integration

Require a clean diff check, an unchanged policy per evidence.same_policy against main, a different raw tree and exact notes validation using delivery.notes_text. Open one PR to develop with the version and exact What to Test text. Require fresh hosted iOS 26 and 27 proofs from one attempt, both gate and protected observer success, and the regression checks above. Verify the merged parents and tree, then require verified reuse of both proofs on the develop push. Record the results on the PR. Keep the branch until its work is preserved in main or a durable version tag.
