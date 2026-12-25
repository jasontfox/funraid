# Protect Funraid history and measure existing simulator coverage

## Why this comes first

A future verifier will run from main. Without protection a direct push could replace it, and a moved version tag would no longer identify the published commit. The owner also needs to know whether faster CI preserves each test and how much runner time it saves. Compare exact case identities because a new class can mask an omitted class at equal counts.

## Goals and non-goals

Protect repository history and establish comparable coverage and cost measurements.

The starting point is v0.25.0. Main at 08ec116 and develop at d783451 share tree 21075daae75b8e1d0785754e2636a5c6b20881c0. Current PRs into develop run two independent hosted jobs. Only a manual develop dispatch can upload. Keep both workflows, signing policy, test selection and release counter intact. This increment introduces no required status, evidence reuse, distribution, merge strategy change or branch retirement.

## Protect the starting point

Owner authorization is required before protection changes or hosted measurement. The sole repository writer can merge through a PR without another approver. Nobody can bypass review, force-push or delete main, or change or delete existing version tags. Develop retains its protections and exclusive TestFlight access. Pause on unaccounted changes to the saved repository state or a new writer or signer. Preserve unrelated work and retain protections even if measurement fails.

## Measurement architecture

A temporary workflow produces sanitized test reports. An independent reviewer compares them with the historical inventory and joins the results to Actions job records by run, attempt and job ID.

Reconstruct the seven Actions runs around PR 94 and the last six eligible app deliveries from retained metadata. Record source IDs and attempts, tree, event, UTC endpoints, job outcomes, cancellations and retry history. Deduplicate jobs carried forward across retries within a run by lane, step intervals and job times. Flag ambiguous overlaps. Sum intervals for jobs assigned a runner across parallel jobs and subtract endpoints for elapsed time. Report jobs that never obtained a runner separately. In the seven-run sample, all seven cancellations lack runners and steps. Check annotations confirm acquisition failure. Of 9,334 job seconds, 6,305 elapsed without a runner, 2,768 were simulator jobs and 261 were signing and upload. Separate simulator, signing, owner waits and Apple processing. Report missing endpoints and denominators. Never infer billing or tester availability from a green run.

Use a separate temporary read-only hosted measurement workflow on the develop PR. Run only the reviewed candidate with synthetic inputs, pinned actions, no persistent checkout credentials, caches, environment or secrets. Verify app, test, dependency and project inputs against the starting tree. Retain the existing unconditional checks. Each lane is one simulator configuration, iOS 26 or iOS 27. For each lane collect three independent cold jobs with clean build data and isolated simulators. Repeat once within each job with the same build data and simulator for a paired warm sample. Keep these measurements separate from historical uninstrumented timings.

Match the Funraid Debug scheme and existing toolchains. On Xcode 26.6 use the highest available iOS 26 iPhone simulator, preferring 17e, for DockerClientTests and ActionButtonStyleTests followed by the full suite. On Xcode 27.2 (27B52) use SDK and runtime 27.2 and iPhone 17e for the full suite. Record runner image, SDK, device and runtime build. Exclude mismatched or incomplete pairs and retain failure records. Measure cold and warm at the lane level since the full suite on Xcode 26.6 follows targeted tests.

## Acceptance and recovery

Compare case IDs for omissions, screenshots for visible changes, coverage for exercised code and durations for slower cases. Compare each separate coverage-enabled result bundle with a reviewed inventory derived from PR 94 case logs, the shared scheme and test sources. Resolve any missing historical identities by independent execution on the frozen source. Require enabled FunraidTests, exact case IDs and multiplicities, successful outcomes, per-case durations and both ActionButtons-Standard.png and ActionButtons-Accessibility.png from each targeted run. Record image digests and inspect both sizes. Extract per-file line and function hits with xccov, retaining executable and covered sets, including zero-hit entries. Compare like toolchains and phases and explain variation before accepting. Preserve existing assertions and check permissions, refresh, recovery and Docker behavior explicitly.

Keep raw bundles private. Export only sanitized measurements and synthetic screenshots. Record the reviewed commit, run links, inventory, coverage and cost tables, rule trials, gaps and reviewer decision. Each negative fixture must block acceptance. A missing class at equal counts invalidates case identity, a disabled target invalidates scheme coverage and cancellation invalidates even complete-looking partial results. Any unresolved gap blocks the next increment, which adds machine-verifiable test evidence to both workflows. Remove temporary instrumentation through review while preserving original CI and protections. Target develop until the reviewed migration switches ordinary PRs to main.

## Alternatives and limits

A required status now could lock out repairs before a trusted publisher exists. A second approval would block the sole contributor. Local simulator runs provide an independent check over SSH but cannot establish hosted runner costs. Permanent coverage instrumentation would change normal timings and retain unnecessary data.

## Risks and mitigations

Limit measurement to six extra hosted Mac jobs at 45 minutes each, at most 270 job minutes. Compare actual minutes with this ceiling. Verify runner eligibility before starting. Allow no automatic retries. Stop for owner review before spending more on replacements. Three pairs per lane reveal run-to-run variation and distinguish build reuse from changes in test cost. Six historical deliveries provide a comparison across releases where evidence survives. Neither sample establishes long-term reliability. Keep later comparisons separate when toolchains or workloads differ.
