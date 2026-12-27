# CI reliability and cost observations

## Decision and scope

Keep protected main and explicit TestFlight delivery while measuring the first six consecutive ordinary app changes after cutover. A migration, a docs PR or a hotfix belongs in its own cohort. Keep failed, abandoned and pending changes visible. Start at the first live trunk delivery. No new CI job, write permission or release is needed. Read existing Actions and Apple evidence to avoid adding work to the path being measured.

## Method

Compare with the six historical deliveries in [the baseline](ci-baseline-results.md), separating comparable dual-lane changes. Use UTC timestamps and immutable run, attempt, job and tree identities. Count a carried job once by original attempt, times and steps. Sum acquired Mac job intervals even when they overlap. Compute latency by endpoint subtraction. Keep queue, owner delay, Apple processing and compute separate. Never infer availability from a green run. Treat missing values as unknown.

Look for lower median simulator cost and time to verified internal availability without reducing first-pass success. Report sample sizes, ranges, means and medians where available. Check every eligible reuse for extra simulator starts, incorrect approvals, coverage loss and duplicate uploads. A regression requires investigation. Disable defective reuse and require fresh proof through protected review. Keep retries manual. Inconclusive evidence extends observation.

## Completion

Publish sanitized observations and a repeatable worksheet. An independent reader must reproduce totals and distinguish missing evidence from zero. Keep the final assessment open until enough eligible changes have occurred. Historical endpoints may still limit comparisons. Preserve the controls even if reporting is discontinued.

## Sample boundaries

Take the first six ordinary feature or fix PRs targeting main opened after the December 27, 2026 08:20:11 UTC internal confirmation. Order by opening time then PR number. Count each PR once including closed, failed and pending work. Skip migration, docs, hotfix and infrastructure-only PRs without resetting the sequence. Record them separately. Report all six outcomes and identified subsets. First-pass rates use only observed first attempts at final heads with pending outcomes listed separately. For cost per delivery combine constituent PRs and count a shared job once. Compare like-for-like dual-lane deliveries separately.

At six, report descriptive results only. Any safety violation requires immediate investigation. Treat a higher median cost, slower availability or lower comparable first-pass rate as a regression to investigate. Recommend expansion only for strictly lower medians, at least baseline reliability and zero safety failures with complete comparable evidence. Ties or missing evidence keep existing controls and extend in fixed six-PR blocks, preserving prior results. If historic Apple timestamps remain unavailable, leave that comparison unknown regardless of new sample size.

## Detailed Implementation Plan

1. Create docs/designs/ci-cutover-results.md. The measurement worker extracts sanitized UTC rows from PR 129 and its source attempts, main rehearsals and live run 52079620270, the verified Apple readback, PRs 134 and 135 and their publisher runs. Preserve raw intervals, queue bounds, retry history, tree and job identities. Keep aborted or unacquired jobs distinct. Record unavailable endpoints explicitly. Keep private raw inputs outside Git.
2. In parallel a baseline analyst checks the historical six and creates docs/designs/ci-comparison.md with the comparable subset, calculations and future worksheet. Define a fixed cutoff, consecutive entry order, exclusions, pending outcomes, rates and how to treat more than one PR per delivery. Include every observation field in the theme. Avoid new automation or workflow permissions.
3. An independent tester cross-checks the sanitized rows and statistics against GitHub and prior records. Exercise overlap, inherited attempts, long queues, abandoned work and missing timestamps. Verify links, prose-only eligibility and the narrow limits of the recommendation. Resolve discrepancies before one protected documentation PR. Record this reporting PR separately after verification. Keep the sample open and preserve protections.


## Evidence contract

The 0.25.2 cutover and PR 134 are migration observations. PR 135 is documentation. None fills an ordinary slot. The historical dual-lane comparison has three deliveries out of six. Count first-attempt successes for both required lanes together and live runs separately. Count reuse hits per lane with an eligible, authenticated original proof on the exact tree under matching policy. Record unavailable or uncertain eligibility separately. A green protected status without the current PR identity and required lane evidence or a valid documentation exemption is a false approval. See [PR evidence](../../CONTRIBUTING.md#pr-evidence) and [delivery checks](../internal-testflight.md#rehearse-and-deliver). Availability requires valid processing, exact notes and intended group readback on the same Apple build.

## Alternatives considered

An additional reporting workflow could collect timestamps automatically but would add queue activity and policy maintenance. A release-only sample would omit abandoned work. Use existing read-only records and keep both PR and delivery views.

## Risks and mitigations

Evidence expires. Capture sanitized timestamps and digests promptly. Treat missing records as gaps. Small cohorts, different app changes and hosted runner contention limit comparisons. Publish distributions and avoid attributing a change to any single cause.
