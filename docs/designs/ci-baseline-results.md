# CI baseline and starting-point protection results

## Setup and review

On 25 December 2026 the owner authorized the staged migration and kept live releases on hold. The owner confirmed sole write access, a single signing and upload path, Apple acceptance of build 1033, zero pending uploads and automatic internal assignment. The captured starting state at 16:39:07 UTC showed an empty Actions queue and no open PRs. [v0.25.0 source release](https://github.com/jasontfox/funraid/releases/tag/v0.25.0)

| Starting ref | Object | Peeled commit or tree |
| --- | --- | --- |
| `refs/heads/main` | `08ec116ce951ddd6d13ba9ba498b059975a1fde4` | Tree `21075daae75b8e1d0785754e2636a5c6b20881c0` |
| `refs/heads/develop` | `d783451f1bc9354f765bdfb418755ad8add79139` | Tree `21075daae75b8e1d0785754e2636a5c6b20881c0` |
| `refs/tags/v0.25.0` | `46685f5d83752f5648824c58a0b7a1476833c464` | Commit `b89485aff16fe49ae0d8103d7d6e34e92deeb627` |

Fresh EGM Goldfish design review (`scope_check`) cleared `3b9cbd9933bf366585a72bfc49ba8aab23d8fca3` after revisions clarified authority, lane scope, sampling costs and negative-fixture acceptance. Fresh implementation plan review (`plan_final`) cleared `f5630bcc43f4eff79f213254594db74080c5c3cb` after revisions specified inventory sources, coverage keys, sanitized outputs and final candidate checks.

## Settings readback and enforcement trial

| Scope | Effective readback |
| --- | --- |
| [Main rule 30507168](https://github.com/jasontfox/funraid/rules/30507168) | Active on `refs/heads/main`. PR required, zero approvals, no required checks or bypass. Deletion and non-fast-forward updates blocked. |
| [Tag rule 30507169](https://github.com/jasontfox/funraid/rules/30507169) | Active on `refs/tags/v*`, with an empty bypass list. Updates and deletion blocked. All 29 existing tag objects and their peeled targets matched before and after. |
| [Develop rule 29728003](https://github.com/jasontfox/funraid/rules/29728003) | PR required, zero approvals, deletion and non-fast-forward updates blocked. |
| Repository | Default main. Merge, squash and rebase enabled. Automatic source branch deletion off. |
| Actions | Default read permissions. Actions PR approvals off. All actions allowed, SHA pinning optional at the repository level and approval required from first-time fork contributors. Retention ceiling 90 days. |
| TestFlight | Environment 31045193533, branch protection rule 76948284 and exact develop branch policy 71301945. Upload switch read back enabled. Operator release hold in effect. Zero repository Actions secrets and six environment secrets by count. |
| Existing workflows | Internal TestFlight 456963401, last run number 35, and iOS 26 tests 467233936, last run number 9, at capture. |

Trial base and head used `refs/heads/ci-trial-56adf7a8eab2bae5-base` and `refs/heads/ci-trial-56adf7a8eab2bae5-head`. The tag was `refs/tags/ci-trial-56adf7a8eab2bae5-tag`. The base and tag started at `3deef731648caeff264c7bce14b91059ad3cb6aa`. The head was the starting main commit. Exact-ref trial rules 30507484 and 30507485 had empty bypass lists. GitHub returned GH013 with the corresponding rule for each denied operation. The branch rejected a direct fast-forward, a rewind and deletion. The tag rejected an update and deletion. The rejected operations preserved the starting tips.

The permitted PR merged as `0cc69ebeb66e85019b4c2b7f17651eb221edd8f6` with parents `3deef731648caeff264c7bce14b91059ad3cb6aa` and `08ec116ce951ddd6d13ba9ba498b059975a1fde4`, in that order. The fetched tree matched the baseline. The trial merge was preserved in a verified private bundle. Trial rules and refs were removed with guarded cleanup. The main and develop tips, existing tag objects and targets, and unrelated feature branch matched the saved state. [Trial PR #97](https://github.com/jasontfox/funraid/pull/97)

## Historical test and occupancy evidence

PR 94 logs yielded the same 221 distinct full-suite case IDs on both lanes and 50 distinct iOS 26 targeted cases contained in that inventory. The versioned inventory records the exact case IDs. Case logs came from attempt 1 jobs 159796982940 and 159796982367. [iOS 27 attempt](https://github.com/jasontfox/funraid/actions/runs/51693367941/attempts/1), [iOS 26 attempt](https://github.com/jasontfox/funraid/actions/runs/51693367954/attempts/1)

Historical screenshot artifact 17812580329 contained both action button captures. Standard measured 960 × 1113 with SHA-256 `ea62f18f54f3a73b8fab1afc6020e198bc03856ac96d21a1d646733c5baaffa6`. Accessibility measured 960 × 2376 with SHA-256 `6daeb93b19ae80fdb8ae6d343c8fa46be46e9289bf5000574ab2524a697a0b26`. [Historical artifact](https://github.com/jasontfox/funraid/actions/runs/51693367954/artifacts/17812580329)

| Sample event | Actions runs and attempt ranges |
| --- | --- |
| PR 94 | [51693367941, attempt 1](https://github.com/jasontfox/funraid/actions/runs/51693367941/attempts/1), [51693367954, attempt 1](https://github.com/jasontfox/funraid/actions/runs/51693367954/attempts/1) |
| Develop integration | [51694370777, attempts 1–2](https://github.com/jasontfox/funraid/actions/runs/51694370777/attempts/2) |
| Delivery dispatch | [51694396341, attempts 1–3](https://github.com/jasontfox/funraid/actions/runs/51694396341/attempts/3) |
| Sync PR | [51703774559, attempts 1–2](https://github.com/jasontfox/funraid/actions/runs/51703774559/attempts/2), [51703774689, attempts 1–4](https://github.com/jasontfox/funraid/actions/runs/51703774689/attempts/4) |
| Develop reconciliation | [51713868944, attempt 1](https://github.com/jasontfox/funraid/actions/runs/51713868944/attempts/1) |

Of the 9,334 reported job-seconds in the seven-run sample, 3,029 were acquired Mac job-seconds across eight starts. Simulator jobs account for 2,768 seconds and signing and upload for 261 seconds. All seven cancelled intervals, totaling 6,305 job-seconds, had no assigned runner or execution steps. Job annotations confirmed runner acquisition timeouts. Cancellation intervals can overlap. Billing and exact historical checkout trees remain unverified.

## Historical app deliveries

| Version · app / release / sync PRs | Source release UTC | CI upload, UTC | Apple availability or tester evidence | Mac starts · simulator + signing seconds | Unacquired cancellations · retries |
| --- | --- | --- | --- | ---: | ---: |
| [0.21.1](https://github.com/jasontfox/funraid/releases/tag/v0.21.1) · 73 / 74 / 75 | Dec 15 03:04:15 | Unknown. Project build 26 verified locally. | Paired iPhone reviewed the candidate. TestFlight unknown. | Unknown | Unknown |
| [0.21.2](https://github.com/jasontfox/funraid/releases/tag/v0.21.2) · 76 / 77 / 78 | Dec 16 01:27:26 | Runbook records manual Organizer upload of build 27, time unknown. Later bootstrap [1012](https://github.com/jasontfox/funraid/actions/runs/49910624891/attempts/4) Dec 16 22:57:43 from a different tree. | SDK plan confirms later 1012 internal delivery, time unknown. | Unknown for build 27 | Unknown for build 27 |
| [0.22.0](https://github.com/jasontfox/funraid/releases/tag/v0.22.0) · 85 / 86 / 87 | Dec 17 03:47:22 | [1015](https://github.com/jasontfox/funraid/actions/runs/49969029280/attempts/1), Dec 17 03:46:41 | Unknown | 7 · 1,199 + 231 | 0 · 2 |
| [0.23.0](https://github.com/jasontfox/funraid/releases/tag/v0.23.0) · 88 / 89 / 90 | Dec 24 22:40:46 | [1024](https://github.com/jasontfox/funraid/actions/runs/51663362412/attempts/6), Dec 24 22:38:54 | Apple confirmed availability, time unknown. | 8 · 2,417 + 210 | 26 · 13 |
| [0.24.0](https://github.com/jasontfox/funraid/releases/tag/v0.24.0) · 91 / 92 / 93 | Dec 25 00:00:53 | [1028](https://github.com/jasontfox/funraid/actions/runs/51684484108/attempts/2), Dec 24 23:59:32 | Apple confirmed availability, time unknown. | 8 · 2,614 + 231 | 2 · 2 |
| [0.25.0](https://github.com/jasontfox/funraid/releases/tag/v0.25.0) · 94 / 95 / 96 | Dec 25 01:43:01 | [1033](https://github.com/jasontfox/funraid/actions/runs/51694396341/attempts/3), Dec 25 01:34:33 | [Tester confirmed downloading](https://github.com/jasontfox/funraid/pull/95), time unknown. | 8 · 2,768 + 261 | 7 · 7 |

The two patch versions used feature PRs and add product behavior. No sampled version is a dedicated hotfix or docs-only release. Treat SDK transition 0.22.0 and the bootstrap as separate from the comparable dual-lane feature cohort.

Actions scope includes feature, integration, delivery and reconciliation runs attributable to each version. Retries count extra run attempts. Occupancy requires an assigned runner and execution steps. Carried-forward jobs with identical runner, steps and times count once within a run. No-runner cancellations include downstream cancellations. Annotations confirm acquisition timeout in 14 of 26 cancellations at 0.23.0, both at 0.24.0 and all seven at 0.25.0. The seven-run v0.25.0 planning sample has 3,029 acquired job-seconds. The other 6,305 seconds of reported job intervals were cancelled without acquisition. Queue intervals can overlap. The runs' PR head SHAs identify proposed heads. Exact tested trees need independent checkout/log evidence.

For the dual-lane cohort (n=3), mean, median and range were 43.33, 43.57 and 40.28–46.13 simulator minutes and 47.23, 47.42 and 43.78–50.48 total acquired Mac minutes per delivery. PR-open-to-upload elapsed time was 113.49, 71.78 and 59.05–209.65 minutes. Both final PR lanes passed on the first attempt for two of three releases. Zero of three dispatches passed on the first attempt. The SDK transition uploaded on its first develop push attempt after a revised PR fixed the toolchain pin. Bootstrap build 1012 uploaded on attempt four after three acquisition timeouts, using 454 acquired job seconds. No evidence reuse existed.

CI times are the client's success log after the Apple submission request. Apple processing durations, group/notes readback timestamps and PR-to-internal times are unknown. The availability observations for 1024 and 1028 are from the UI improvements design. Handoff, local-check timestamps, owner delay and protected-status timestamps are unavailable or inapplicable.

## Independent local validation

The clean SSH checkout tested revision `81be5989a46dbdf9a733a207c936db6234b78fac` on disposable iPhone 17e simulators. Offline fixtures rejected the equal-count case substitution, disabled target and cancelled job. The iOS 26 targeted and full suites matched 50 and 221 passing IDs. The iOS 27 full suite matched 221. Cold and warm coverage sets matched within each local suite. Both screenshot sizes matched the historical digests. Targeted/full cold and warm elapsed seconds were 267.17/24.57 and 21.89/22.12 on iOS 26. Full-suite cold and warm times were 117.09 and 64.08 on iOS 27. Local samples are excluded from hosted cost.

## Hosted measurements on PR 98

Both lanes used iPhone 17e. The iOS 26 jobs used macos26 image 20261215.0569.1, Xcode 26.6 (17F113), SDK 26.5 and runtime 26.5 (23F77). The iOS 27 jobs used macos27 image 20261216.0451.1, Xcode 27.2 (27B52), SDK 27.2 and runtime 27.2 (24B8117). The frozen base was `d783451f1bc9354f765bdfb418755ad8add79139`. Measurement revisions preserved app, test, dependency and project inputs from the baseline. The recovery revisions changed only the temporary workflow. [PR 98](https://github.com/jasontfox/funraid/pull/98)

| Run | PR head | Tested merge | Tested tree |
| --- | --- | --- | --- |
| [51819368154](https://github.com/jasontfox/funraid/actions/runs/51819368154/attempts/1) | `81be5989a46dbdf9a733a207c936db6234b78fac` | `de3946983d306c986200135372f29bce57970148` | `0ffa9342e2f2e77a1f14a10b3893a67f8162c4fc` |
| [51824056169](https://github.com/jasontfox/funraid/actions/runs/51824056169/attempts/1) | `dedd5491be324bccb9c884a288057a2c1b1e3c18` | `f24095686734eda72c725289ec68de677904b108` | `4321dad85170fe52acd3686d64711a2f11ef9901` |
| [51831895799](https://github.com/jasontfox/funraid/actions/runs/51831895799) | `780b5cdb222c66a3b09e3bc83298035691c85fa9` | `285626a9c9c66c3a2c7d040a2f91a213078f99ff` | `1063b12fa366962a994e2a33065937b9ac29a834` |

All times below are seconds. Cold and warm columns show targeted/full on iOS 26 and full on iOS 27. Each artifact matched its job, attempt and GitHub digest.

| Lane and replica | Attempt | Job | Artifact ID | Cold | Warm | Acquired |
| --- | ---: | --- | ---: | ---: | ---: | ---: |
| 26-1 | 1 | [160217426706](https://github.com/jasontfox/funraid/actions/runs/51824056169/job/160217426706) | 17863543947 | 235.4/217.7 | 107.0/152.9 | 1,011 |
| 26-2 | 1 | [160202457449](https://github.com/jasontfox/funraid/actions/runs/51819368154/job/160202457449) | 17862426705 | 278.1/220.9 | 162.7/189.7 | 1,186 |
| 26-3 | 1 | [160202457061](https://github.com/jasontfox/funraid/actions/runs/51819368154/job/160202457061) | 17862671638 | 219.3/162.0 | 94.4/92.1 | 862 |
| 27-1 | 2 | [160248590977](https://github.com/jasontfox/funraid/actions/runs/51831895799/job/160248590977) | 17867772622 | 428.2 | 230.3 | 891 |
| 27-2 | 3 | [160255139844](https://github.com/jasontfox/funraid/actions/runs/51831895799/job/160255139844) | 17869150376 | 408.7 | 207.0 | 812 |
| 27-3 | 1 | [160202457617](https://github.com/jasontfox/funraid/actions/runs/51819368154/job/160202457617) | 17863615760 | 378.9 | 176.3 | 745 |

The six independent jobs used 5,507 acquired seconds (91.78 Mac-job minutes) against the 270-minute ceiling. The cold iOS 26 full suite followed the targeted suite and reused its build data. Historical jobs had no coverage instrumentation. These samples establish observed timing ranges for each measured configuration.

All 18 suite results matched the enabled FunraidTests target, expected passing IDs and multiplicities, with valid per-case times. Covered/executable counts held across cold and warm phases. The validator found no executable or covered key differences between replicas within matched lanes, phases and suites.

| Hosted suite | Lines | Functions |
| --- | ---: | ---: |
| iOS 26 targeted | 1,651/7,289 | 365/1,718 |
| iOS 26 full | 3,936/7,289 | 880/1,718 |
| iOS 27 full | 3,932/7,265 | 876/1,694 |

Screenshot review covered Standard at 960 × 1113 and Accessibility at 960 × 2376. All 12 hosted images matched the corresponding PR 94 digests, establishing pixel equivalence to the reviewed sizes. The full inventory retained the permission, refresh, recovery and Docker cases.

## Queue gaps and acceptance

No-runner cancellations affected three slots on 51819368154, two on 51824056169 and two on 51831895799 attempt 1. The reviewed recovery scheduled only unassigned slots and individually retried the last two slots after confirming non-acquisition. Carried-forward jobs count once. An intermediate ordinary iOS 26 run had four no-runner cancellations, with reported intervals totaling 3,603 seconds. The ordinary iOS 27 check passed on that revision. The scheduling correction allowed the remaining measurements to proceed while keeping the iOS 26 gap open until a fresh pass on unchanged inputs. [Intermediate iOS 26, attempts 1–4](https://github.com/jasontfox/funraid/actions/runs/51824056173/attempts/4), [intermediate iOS 27](https://github.com/jasontfox/funraid/actions/runs/51824056139/attempts/1)

Both ordinary checks passed on the last measurement head, with upload skipped. No live release occurred. The coordinator accepted the measured evidence and the accounted-for queue gaps. Final closeout requires the documentation-only candidate to match frozen inputs and pass both ordinary checks on its exact merge tree. The PR records those checks after instrumentation removal. [iOS 26, attempt 2](https://github.com/jasontfox/funraid/actions/runs/51831895933/attempts/2), [iOS 27 and skipped upload, attempt 3](https://github.com/jasontfox/funraid/actions/runs/51831895851/attempts/3)
