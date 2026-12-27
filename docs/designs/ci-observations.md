# CI reliability and cost observations

## Decision and scope

Keep protected main and explicit TestFlight delivery while measuring the first six consecutive ordinary app changes after cutover. A migration, a docs PR or a hotfix belongs in its own cohort. Keep failed, abandoned and pending changes visible. Start at the first live trunk delivery. No new CI job, write permission or release is needed. Read existing Actions and Apple evidence to avoid adding work to the path being measured.

## Method

Compare with the six historical deliveries in [the baseline](ci-baseline-results.md), separating comparable dual-lane changes. Use UTC timestamps and immutable run, attempt, job and tree identities. Count a carried job once by original attempt, times and steps. Sum acquired Mac job intervals even when they overlap. Compute latency by endpoint subtraction. Keep queue, owner delay, Apple processing and compute separate. Never infer availability from a green run. Treat missing values as unknown.

Look for lower median simulator cost and time to verified internal availability without reducing first-pass success. Report sample sizes, ranges, means and medians where available. Check every eligible reuse for extra simulator starts, incorrect approvals, coverage loss and duplicate uploads. A regression requires investigation. Disable defective reuse and require fresh proof through protected review. Keep retries manual. Inconclusive evidence extends observation.

## Completion

Publish sanitized observations and a repeatable worksheet. An independent reader must reproduce totals and distinguish missing evidence from zero. Keep the final assessment open until enough eligible changes have occurred. Historical endpoints may still limit comparisons. Preserve the controls even if reporting is discontinued.
