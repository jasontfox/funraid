# CI cutover results

The bootstrap through delivery of 0.25.2 (1100) and PR 134 are migration observations. PR 135 is a documentation observation. The [ordinary PR sample](ci-observations.md#sample-boundaries) starts after 2026-12-27 08:20:11 UTC.

## PR and tested-tree identities

| PR | Opened / merged (UTC) | Final head | Tested merge | Landed merge | Tree shared by tested and landed merges |
| --- | --- | --- | --- | --- | --- |
| [129](https://github.com/jasontfox/funraid/pull/129) | Dec 26 17:49:38 / 19:51:45 | `81533c5e1eec180a4227e933e97c3a8a5dd9c4a7` | `410f43c72598718dedc17f89c98612b9937912e4` | `17aa9f9f1d41e1300655d497b06bce2b7fa457e5` | `eaa441daa36389c476005efd102155f6c7692b4a` |
| [134](https://github.com/jasontfox/funraid/pull/134) | Dec 27 08:25:12 / 08:43:23 | `9a3be99435e08ab6f30106742598a248ef39c9ec` | `f160e70614313cc4d6f3226e376034c0734f12f2` | `6ac16387f8270cf294322a82cfb1734beeea0f32` | `21b669f96485aaf23b33f23f4913890b7208ddc3` |
| [135](https://github.com/jasontfox/funraid/pull/135) | Dec 27 08:49:52 / 09:01:08 | `067ebca206a2fa66c7f44b8436f508378cb4b0d1` | `b4a038d702f762cbd67fec2319af93497ed991b8` | `fa939099f16e4fd66f1be32a8ef7aeb9f1ff1eae` | `4966f7f457ef10ef2477850e891b093f4da43bfd` |

PR 129 had independent manual bootstrap review and an exact head acknowledgment, with 178 offline cases passing on Linux and macOS. PR 134 also acknowledged its exact policy-changing head. The former observer rejected bootstrap as expected, before the protected publisher was required. The exact review and handoff timestamps are unknown. PR 134 added five isolated branch checks and passed 182 offline tests. PR 135 passed four contributor walkthroughs and 182 offline tests. Its documentation changes required no policy acknowledgment. Its diff includes paths outside the prose exemption, including `AGENTS.md` and `docs/internal-testflight.md`, so both simulator lanes ran. [Bootstrap observer](https://github.com/jasontfox/funraid/actions/runs/51999740851) · [Publish PR 134](https://github.com/jasontfox/funraid/actions/runs/52083045298/job/161044050038) · [Publish PR 135](https://github.com/jasontfox/funraid/actions/runs/52084983293/job/161050283996)

The publishers verified fresh proofs for both lanes on each current PR tree. The protected statuses were 62632347953 at 08:43:02 UTC for PR 134 and 62632924752 at 09:01:01 UTC for PR 135. PR-open-to-status took 17m 50s and 11m 09s, respectively. Status-to-merge took 21s and 7s. The latter intervals are elapsed bounds for the merge handoff. Separate owner decision timestamps are unknown.

## Actions intervals

All intervals are UTC on Dec 26, 2026 for run 51985185019 and Dec 27, 2026 for the remaining runs. Each job cell gives the job ID and outcome. Executed jobs and unacquired cancellations include the raw GitHub start–completion interval. Skipped jobs had no runner or steps. An em dash means the job was absent. Unacquired cancellations had runner ID zero and no steps. GitHub reports retry run starts up to 2s before attempt creation and some skipped completions before starts. Retain the run endpoints and exclude skipped placeholders from compute and latency calculations.

| Run/attempt | Created / started | Selector | iOS 26 | iOS 27 | Gate |
| --- | --- | --- | --- | --- | --- |
| [51985185019/1](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/1) | 17:49:41 / 17:49:41 | 160730510725 17:49:48–17:50:01 pass | 160730633764 18:00:05–18:11:28 pass | 160730633907 17:50:01–18:05:02 unacquired | 160738887001 18:11:34–18:11:46 fail |
| [51985185019/2](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/2) | 18:12:15 / 18:12:14 | 160739197733 18:12:22–18:12:33 pass | 160739314559 18:12:34–18:27:34 unacquired | 160739314556 18:12:34–18:27:34 unacquired | 160745204665 18:27:41–18:27:49 fail |
| [51985185019/3](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/3) | 18:28:14 / 18:28:13 | 160745453256 18:28:20–18:28:35 pass | 160745585696 18:28:35–18:43:36 unacquired | 160745585751 18:28:35–18:43:36 unacquired | 160751359161 18:43:42–18:43:50 fail |
| [51985185019/4](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/4) | 18:44:21 / 18:44:20 | 160751641722 18:44:39–18:44:54 pass | 160751849338 18:44:55–18:59:55 unacquired | 160751849330 18:44:55–18:59:55 unacquired | 160757521160 19:00:02–19:00:12 fail |
| [51985185019/5](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/5) | 19:10:16 / 19:10:14 | 160761561562 19:10:21–19:10:32 pass | 160761666415 19:10:32–19:25:32 unacquired | 160761666353 19:10:40–19:17:30 pass | 160767436993 19:25:40–19:25:55 fail |
| [51985185019/6](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/6) | 19:36:02 / 19:36:01 | 160771465232 19:36:09–19:36:22 pass | 160771592429 19:41:26–19:49:56 pass | 160771592450 19:41:27–19:46:18 pass | 160776723658 19:50:03–19:50:22 pass |
| [52045042295/1](https://github.com/jasontfox/funraid/actions/runs/52045042295/attempts/1) | 02:33:50 / 02:33:50 | 160922544390 02:34:00–02:34:21 pass | 160922707323 skipped | 160922707882 skipped | 160922706536 02:34:28–02:34:49 pass |
| [52079307672/1](https://github.com/jasontfox/funraid/actions/runs/52079307672/attempts/1) | 08:08:27 / 08:08:27 | 161032018321 08:08:35–08:08:50 pass | 161032144422 skipped | 161032144005 skipped | 161032142637 08:09:08–08:09:29 pass |
| [52079620270/1](https://github.com/jasontfox/funraid/actions/runs/52079620270/attempts/1) | 08:11:22 / 08:11:22 | 161033026116 08:11:32–08:11:53 pass | 161033199182 skipped | 161033199571 skipped | 161033197660 08:12:11–08:12:37 pass |
| [52081147956/1](https://github.com/jasontfox/funraid/actions/runs/52081147956/attempts/1) | 08:25:15 / 08:25:15 | 161037941193 08:25:22–08:25:33 pass | 161038052539 08:30:37–08:42:04 pass | 161038052577 08:35:36–08:41:53 pass | 161043857711 08:42:14–08:42:34 pass |
| [52083824500/1](https://github.com/jasontfox/funraid/actions/runs/52083824500/attempts/1) | 08:49:55 / 08:49:55 | 161046553374 08:50:02–08:50:36 pass | 161046803184 08:50:39–09:00:16 pass | 161046803225 08:50:55–08:58:12 pass | 161050126595 09:00:22–09:00:37 pass |

| Run/attempt | Created / started | Signing and upload | Confirm internal build | Publisher |
| --- | --- | --- | --- | --- |
| [51985185019/1](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/1) | 17:49:41 / 17:49:41 | 160739005203 skipped | 160739006898 skipped | — |
| [51985185019/2](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/2) | 18:12:15 / 18:12:14 | 160745298079 skipped | 160745299389 skipped | — |
| [51985185019/3](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/3) | 18:28:14 / 18:28:13 | 160751446814 skipped | 160751447516 skipped | — |
| [51985185019/4](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/4) | 18:44:21 / 18:44:20 | 160757635303 skipped | 160757635315 skipped | — |
| [51985185019/5](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/5) | 19:10:16 / 19:10:14 | 160767583615 skipped | 160767583294 skipped | — |
| [51985185019/6](https://github.com/jasontfox/funraid/actions/runs/51985185019/attempts/6) | 19:36:02 / 19:36:01 | 160776889460 skipped | 160776890354 skipped | — |
| [52045042295/1](https://github.com/jasontfox/funraid/actions/runs/52045042295/attempts/1) | 02:33:50 / 02:33:50 | 160922867636 skipped | 160922867996 skipped | — |
| [52079307672/1](https://github.com/jasontfox/funraid/actions/runs/52079307672/attempts/1) | 08:08:27 / 08:08:27 | 161032366335 skipped | 161032366326 skipped | — |
| [52079620270/1](https://github.com/jasontfox/funraid/actions/runs/52079620270/attempts/1) | 08:11:22 / 08:11:22 | 161033447749 08:12:42–08:18:01 pass | 161035349271 08:18:24–08:20:11 pass | — |
| [52081147956/1](https://github.com/jasontfox/funraid/actions/runs/52081147956/attempts/1) | 08:25:15 / 08:25:15 | 161044036142 skipped | 161044036871 skipped | — |
| [52083045298/1](https://github.com/jasontfox/funraid/actions/runs/52083045298/attempts/1) | 08:42:37 / 08:42:37 | — | — | 161044050038 08:42:44–08:43:05 pass |
| [52083824500/1](https://github.com/jasontfox/funraid/actions/runs/52083824500/attempts/1) | 08:49:55 / 08:49:55 | 161050266731 skipped | 161050266658 skipped | — |
| [52084983293/1](https://github.com/jasontfox/funraid/actions/runs/52084983293/attempts/1) | 09:00:40 / 09:00:40 | — | — | 161050283996 09:00:47–09:01:02 pass |

## Compute and queue

Acquired Mac seconds are the sum of each distinct Mac job's completion minus start, including overlapping intervals. Acquired jobs had a runner and execution steps. The retry job IDs, intervals and step records were distinct. No inherited execution was counted again. PR 129's first five gates failed with incomplete lanes after eight unacquired cancellations. Those intervals sum to 7,203 job-seconds, including overlap. They consumed zero acquired job-seconds. Attempts 1 and 5 each acquired one simulator lane, but only attempt 6 completed both. Its lanes overlapped for 291s. [Source run and retries](https://github.com/jasontfox/funraid/actions/runs/51985185019)

| Scope | Acquired simulator seconds | Signing and upload seconds | Acquired Mac starts | Extra attempts | Unacquired cancellations |
| --- | ---: | ---: | ---: | ---: | ---: |
| PR 129, all attempts | 1,894 | 0 | 4 | 5 | 8 |
| Main rehearsals, combined | 0 | 0 | 0 | 0 | 0 |
| Live dispatch | 0 | 319 | 1 | 0 | 0 |
| **0.25.2 cutover delivery, combined** | **1,894** | **319** | **5** | **5** | **8** |
| PR 134 and publisher | 1,064 | 0 | 2 | 0 | 0 |
| PR 135 and publisher | 1,014 | 0 | 2 | 0 | 0 |

PR 129 acquired simulator intervals were 683s, 410s, 510s and 291s. The combined cutover delivery used 2,213 Mac-job seconds (36m 53s). PR 134 used 17m 44s and PR 135 used 16m 54s. The nine acquired Mac starts in this ledger account for 4,291s. These are observed job intervals. Billed minutes and exact runner queue entry times are unknown.

Selector completion to Mac start provides an upper bound for queue plus scheduling overhead. The acquired iOS 26 / 27 bounds were 604s / unacquired on PR 129 attempt 1, unacquired / 8s on attempt 5 and 304s / 305s on attempt 6. PR 134 bounds were 304s / 603s and PR 135 bounds 3s / 19s. The live gate completion to signing start was 5s. Final gate completion to publisher start was 10s for both PRs 134 and 135. Each unacquired cancellation lasted 900–901s. End-to-end delays use timestamps directly. Summing queue or compute across concurrent jobs would overstate elapsed delay.

## Reuse and verified delivery

Both main rehearsals and the live run reused `51985185019.6.160771592429` and `51985185019.6.160771592450`. Each proof matches the tagged tree and policy SHA-256 `a79b2e254551391f88487e69517fb3b118aa0ff4b60016b6431399c5fd4f9eff`. Attempt 6 verified 221 full cases on each lane and 50 targeted cases plus both baseline screenshots on iOS 26. All six eligible lane selections reused validated proofs with zero additional simulator starts. Both rehearsal receipts passed independent checks. The rehearsals made no Apple calls and acquired no Mac runners. [First rehearsal and receipt](https://github.com/jasontfox/funraid/blob/5202f8b/docs/designs/main-rehearsal.md) · [Second rehearsal receipt](https://github.com/jasontfox/funraid/actions/runs/52079307672/artifacts/17963093578)

The source release was published at 02:33:37 UTC on Dec 27. The live run bound the second rehearsal to annotated tag object `3dbb75dac419a290679aa8b30ffe07b5f97ecb6b` on protected main. Workflow run number 100 produced build 1100. Signing verified the internal-only export and archive SHA-256 `c2ae51ad8d527c7972bbcd5539a516650b8a6969bdc8d0c2088bd0691d609533`. Cleanup succeeded. The job recorded one client acknowledgment at 08:17:54.275 UTC. Apple reported upload at 08:18:42 UTC. The later Apple timestamp and client acknowledgment describe separate events. [Source release 499099010](https://github.com/jasontfox/funraid/releases/tag/v0.25.2) · [Upload job](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161033447749)

Confirmation job 161035349271 read back Apple build `c89e5027-1185-47f4-8c9b-22f527b439d6`, with valid processing, exact en-US What to Test notes and access for the intended internal group. The verified result was logged at 08:20:09.977 UTC and the job completed at 08:20:11 UTC. The completion endpoint bounds verified availability. The exact change to valid processing, first moment of group visibility and tester receipt are unknown. One live attempt passed with one upload and no retry. [Confirmation job](https://github.com/jasontfox/funraid/actions/runs/52079620270/job/161035349271)

| Elapsed endpoints (UTC) | Duration |
| --- | ---: |
| Bootstrap PR opened to verified internal availability | 14h 30m 33s |
| Bootstrap merged to verified internal availability | 12h 28m 26s |
| Source release published to verified internal availability | 5h 46m 34s |
| Second rehearsal gate passed to live run creation | 1m 53s |
| Live creation to verified internal availability | 8m 49s |
| Apple reported upload to verified internal availability | 1m 29s |

The rehearsal-to-live interval includes operator reconciliation and dispatch. The owner decision timestamp is unknown. The post-upload interval includes processing, notes, group readback and job completion. Separate Apple processing and metadata durations are unknown.

## Protection exceptions

The disposable protection trials preceded live delivery and remain outside the ordinary sample. PR 130 demonstrated a valid prose exemption and then correct rejection of a mixed PR after eight failed iOS 26 runner acquisitions. PR 131 rejected stale and duplicate acknowledgments and produced one valid dual-lane result before a later invalid acknowledgment superseded it. PR 132 authenticated both original bootstrap proofs through the protected publisher. PR 133 demonstrated strict base updates and blocked a green status posted by the wrong source. All four trials closed unmerged. [PR 130](https://github.com/jasontfox/funraid/pull/130) · [PR 131](https://github.com/jasontfox/funraid/pull/131) · [PR 132](https://github.com/jasontfox/funraid/pull/132) · [PR 133](https://github.com/jasontfox/funraid/pull/133)

Across the measured delivery and subsequent reviews, no unexplained coverage loss, false approval, duplicate upload or extra simulator start on verified reuse was observed. Of the three final PR heads in this ledger, two passed required simulator lanes together on attempt one. The sole live dispatch passed on attempt one. These results document migration behavior. Keep current protections and continue the ordinary sample before making a cost or reliability recommendation.
