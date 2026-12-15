# Dashboard islands verification

- Branding baseline `7047e7d69d04c9e0f66b53edaf51d1336a363026`
- The pre-commit `git diff -- Funraid/DashboardView.swift` has SHA-256 `7bff772453e51e1e45248e4eb12a627dd7486b0a7088bf39dfaf421b674a5c24`.
- Xcode 27.2 (27B52), run over SSH on the Mac with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`

## Scheme tests

| iPhone 17 Pro runtime | Tests passed | Failed | Skipped | Exit status |
| --- | ---: | ---: | ---: | ---: |
| iOS 26.5 (23F77) | 200 | 0 | 0 | 0 |
| iOS 27.2 (24B8117) | 200 | 0 | 0 | 0 |

The final suites ran serially on disposable devices, with separate DerivedData and result bundles. `git diff --check` passed. The code change is confined to `Funraid/DashboardView.swift`.

## Mock walkthrough

- Both iPhone 17 Pro layouts showed the three islands and reachable Diagnostics footer. The revised band has a single 1 pt rule along the bottom, 18 pt side insets, an 18 pt gap between islands, and continuous corners. Separate tint and rule overlays, zero bottom section margins, and 26 pt outer and 25 pt inner corner radii corrected the first build.
- The healthy fixture showed all three drives inside Storage on both runtimes. On iOS 27.2, Storage kept continuous side and bottom outlines with degraded status and expanded warnings. Missing and disabled disks, reported counts, unavailable slot details, and the partial, empty, and unavailable drive messages appeared with the expected fixture data.
- On iOS 26.5, toolbar refresh and pull-to-refresh each returned HTTP 200. Connection settings and Diagnostics opened and dismissed. Server Overview displayed 12% CPU, 25% memory and one day of uptime, Parity History displayed an empty history, and Shares displayed Mock Media.
- The cached failure returned 200, 503, and then 200 on Retry. The summaries stayed visible with a stale timestamp during the failure. The startup fixture showed Loading server during the delayed 503, displayed the error without a stale timestamp, and restored the Dashboard on Retry.
- On the 375 pt iPhone SE (3rd generation) running iOS 26.5, the long name wrapped at Large and Accessibility Extra Extra Extra Large. At the maximum size, summary and expanded drive rows stacked, all three headings remained visible in their islands, and Server Overview opened.
- Accessibility metadata showed heading traits and combined summary values on the Pro and SE devices. VoiceOver rotor navigation and spoken announcements remain pending on a physical device.

The interactive app builds used `CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES` so the app could save the local HTTPS mock profile through Keychain.
