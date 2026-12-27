# CI reliability and cost comparison

The ordinary trunk sample has **0 of 6 PRs**. [The cutover record](ci-cutover-results.md) covers 0.25.2 and PR 134 as migration observations and PR 135 as documentation. Keep the assessment open and retain protected main, exact-tree proof and separate authorization for live delivery. Follow the [observation design](ci-observations.md) and [theme](../themes/ci-and-release-delivery.md).

## Historical reference

The [baseline](ci-baseline-results.md#historical-app-deliveries) covers six app deliveries. Simulator and signing costs below include attributed feature, integration, delivery and reconciliation jobs. Recalculation from the captured attempts sums acquired intervals and counts carried jobs once. Historical PR heads are known, while exact tested trees are unverified. Historical reuse was unavailable.

| Version · app PR | Cohort | Mac starts | Simulator + signing seconds | Unacquired cancellations (timeout confirmed) · retries | PR open → upload seconds | Both final-head lanes first pass · live first pass |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| 0.21.1 · 73 | Earlier local candidate | Unknown | Unknown | Unknown | Unknown | Unknown · unknown |
| 0.21.2 · 76 | Earlier manual upload | Unknown | Unknown | Unknown | Unknown | Unknown · inapplicable |
| 0.22.0 · 85 | SDK transition | 7 | 1,199 + 231 | 0 (0) · 2 | 7,115.379842 | Inapplicable · yes |
| 0.23.0 · 88 | Dual lane | 8 | 2,417 + 210 | 26 (14) · 13 | 12,579.300438 | No · no |
| 0.24.0 · 91 | Dual lane | 8 | 2,614 + 231 | 2 (2) · 2 | 3,543.822150 | Yes · no |
| 0.25.0 · 94 | Dual lane | 8 | 2,768 + 261 | 7 (7) · 7 | 4,307.965293 | Yes · no |

The later 0.21.2 bootstrap build 1012 used another tree. Its fourth attempt uploaded after three acquisition timeouts and used 454 acquired seconds. Keep it separate from build 27. The 0.22.0 live result was a develop push following a toolchain correction.

| Dual-lane metric | Known deliveries | Mean | Median | Range |
| --- | ---: | ---: | ---: | ---: |
| Simulator minutes | 3 of 3 | 43.33 | 43.57 | 40.28–46.13 |
| Total acquired Mac minutes | 3 of 3 | 47.23 | 47.42 | 43.78–50.48 |
| PR open → CI-reported upload minutes | 3 of 3 | 113.51 | 71.80 | 59.06–209.66 |
| PR open → verified internal availability | 0 of 3 | Unknown | Unknown | Unknown |

For each row in minutes, divide seconds by 60 and round the reported statistics to two decimals. Upload deltas subtract the PR opening timestamp from the fractional client acceptance timestamp. The earlier summary truncated each duration to whole seconds before calculating statistics. Total acquired seconds are 2,627, 2,845 and 3,029. The dual-lane cohort had 24 acquired starts, 35 unacquired cancellations (23 confirmed timeouts) and 22 retries. Both final-head lanes passed on their first attempt in **2 of 3** PRs. **0 of 3** live dispatches passed on attempt 1. All six historical PR-to-availability intervals are unknown. The historical upload endpoint is client-reported acceptance. Apple processing and verified notes and group readback times are unknown. Historical handoff, owner delay, local validation and protected status times are unavailable or inapplicable.

## Worksheet for each six-PR block

Inventory main-targeting PRs across all states. Use a fixed, exclusive opening cutoff of **2026-12-27 08:20:11 UTC**, the first live internal confirmation. Sort by opening timestamp then PR number. Enter the first six ordinary app feature or fix PRs once each. Log migration, docs, hotfix and infrastructure-only PRs in an exception register with PR, opening time, cohort and reason. Exclusions leave the sequence intact. Record the reporting PR there after verification. Preserve failed, abandoned and pending entries in their original positions. For additional blocks continue in the same order from the last included PR.

| Row | Fields to capture in UTC unless otherwise indicated |
| --- | --- |
| PR | Block and slot, PR and cohort, implementation handoff, opening time, final revision and timestamp, current outcome, local validation and scenarios if observed, tested head/base/merge/tree, protected status identity, result and timestamp, landed commit/tree and merge time. Use the latest observed head for an open PR and mark its final-head outcome pending. |
| Run and job | Workflow, event (PR, publisher, push, dry rehearsal or live), run ID, creation time, original attempt, job ID, tested tree, lane, runner assignment, start/end, queue endpoints or bounds, setup/runtime install, build, simulator readiness, tests and proof times, steps and conclusion. Keep cancellation cause, inherited jobs and reruns in the history. |
| Lane and protection | Needed lane, policy and toolchain/runtime identity, fresh/reused/exempt decision and reason, authenticated original source run/attempt/job/tree and proof digest, matched case IDs and outcomes, screenshots and coverage evidence where measured. Record eligibility gaps and validate fresh results and reused proofs against the applicable inventories. Verify that the protected status refers to the current PR identity and accepted lane evidence or documented prose exemption. |
| Delivery | Constituent PRs and landed tree, tag object/target/time, source release, notes digest, dry and live run/attempt links and times, owner authorization and dispatch time, signing eligibility, archive verification/time/digest, version/build and acceptance time. Record Apple build ID, valid processing, exact locale/notes, intended group readback and first verified internal availability on that same build. Record tester receipt separately. |
| Exception | Affected ID and check, missing endpoints or reason for exclusion, evidence link, impact and resolution status. Include uncovered cases, false approvals, duplicate uploads and additional simulator starts on valid reuse. |

Use an explicit unknown for missing evidence, inapplicable for a stage outside scope and pending for work in progress. Record zero only with observed evidence. Publish sanitized IDs, timestamps, outcomes and digests. Keep raw private records outside Git.

### Calculations

- **Occupancy.** For jobs with an assigned Mac runner and execution steps, sum job end minus start across unique acquired jobs even when times overlap. Preserve run, original attempt and job identity. Recognize an inherited job with matching runner, step records and times within the run even when its displayed job ID changes. Count one start and one interval. Sum simulator and signing/upload seconds separately. Report starts and minutes per distinct tested tree and per delivery. An incomplete job history leaves the total unknown and may support a labeled lower bound.
- **Retries and queue.** Count extra run attempts above the initial attempt, including those that never acquired a runner. Count unacquired cancellations separately and distinguish confirmed acquisition timeouts, downstream cancellations and unknown causes. Use observed job-ready and runner-start endpoints for queue wait. If only run creation and start are known, their difference bounds creation-to-start and may include dependency wait. For unacquired jobs record available bounds and reported cancelled interval. Keep queue intervals out of acquired occupancy.
- **Elapsed time.** Subtract timestamps directly for handoff to PR, PR to protected status, PR to upload, PR to verified internal availability and any stage intervals with both endpoints. Track owner wait with an observed ready-for-owner timestamp and authorization or dispatch as applicable. Track Apple wait from acceptance to valid processing and separately to verified availability. Leave missing endpoints unknown. Overlapping stages can share wall time.
- **Multiple PRs.** Each eligible PR keeps its slot and own latency endpoints. Link all constituent PRs to one delivery row, including separately classified contributors where applicable. Sum the union of attributed jobs once within that delivery. Use the earliest included app PR opening for delivery-level elapsed time and retain each constituent PR open time. Report delivery and PR sample sizes separately. Keep pre-delivery and abandoned work visible in the PR view and flag mixed-cohort deliveries when reporting like-for-like totals.
- **Rates.** Count PRs with success on the initial attempt for every required lane over PRs with a determinate, observed first-attempt result at their final head. A known failure on any required lane determines failure. Incomplete evidence without a known failure stays unknown. List pending heads separately. For live first pass, use successful attempt-1 live runs over observed live runs with determinate first-attempt outcomes. Pending or unauthorized delivery adds no attempt. On each event and lane use verified reuse hits over eligible opportunities with authenticated original proof of the exact tree under matching policy. Record misses, ineligible and uncertain opportunities separately. A zero denominator is inapplicable.
- **Safeguards.** Check for extra simulator starts on valid exact reuse, uncovered cases or lost screenshot coverage, false approvals and duplicate uploads. Record checked counts and unknowns alongside failures. A false approval is a green protected status without current PR identity and required proof or valid prose exemption. Trace retry history to the Apple build and submission before counting uploads.
- **Report.** For every metric show known count over relevant cohort, pending and unknown counts, raw values and their mean, median and range when defined. Display the full PR block and the comparable dual-lane delivery subset. Compare cost, reliability and availability only where the endpoints and cohorts support it.

At six PRs, report descriptive results and investigate any safety failure, higher comparable median cost, slower median availability or lower comparable first-pass reliability. Disable faulty reuse and require fresh proof through protected review. Keep retries manual. Consider expansion only with strictly lower comparable simulator and availability medians, at least baseline reliability, complete comparable evidence and zero safety failures. If evidence is missing or results tie, preserve controls and extend in fixed six-PR blocks. Historical availability remains unknown until its own endpoints can be verified.
