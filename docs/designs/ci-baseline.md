# Protect Funraid history and measure existing simulator coverage

## Why this comes first

A future verifier will run from main. Today a direct push could replace it, and a moved version tag could change what a tester believes shipped. The owner also needs to know whether faster CI preserves each test and how much runner time it saves. Matching pass counts can conceal a missing class.

The starting point is v0.25.0. Main at 08ec116 and develop at d783451 share tree 21075daae75b8e1d0785754e2636a5c6b20881c0. Current PRs into develop run two independent hosted jobs. Only a manual develop dispatch can upload. Keep both workflows, signing policy, test selection and release counter intact. This increment introduces no required status, evidence reuse, distribution, merge strategy change or branch retirement.

## Protect the starting point

Before changing settings, the owner confirms sole write access, alternate signing paths, pending deliveries and the last accepted Apple build. Record unknowns separately from the CI archive observation of 0.25.0 (1033). Save a dated private copy of refs and tag objects, open PRs, worktree status, rules, effective protections, merge options, writers, Actions permissions and queue, workflow counters, upload switch and deployment policies. Exclude credential values. Preserve the shipping plan and mock worktrees. Stop on changed inputs until reconciled, allowing recorded migration activity.

After owner confirmation, apply two active GitHub rulesets with empty bypass lists. Require a PR on exact main with zero approvals for the solo owner, prohibit deletion and force pushes, and leave required checks empty. Block updates and deletions of v* tags. Leave creation to the owner under the sole-writer assumption. Retain develop protection and its exclusive TestFlight environment. A second writer or alternate signer invalidates this trust assumption and blocks further migration pending review.

Record rule IDs, definitions and effective rules against real refs. Prove enforcement on disposable refs with equivalent isolated rules and an owner account. Check direct update rejection, PR merge success, force and deletion rejection, and tag creation followed by rejected mutation and deletion. Remove only disposable controls and refs after checking their tips and reachability. Never probe writes to main or release tags. Recheck all original tips and settings. Stop on unexpected results and retain protections.

## Measure without changing delivery

Reconstruct the seven Actions runs around PR 94 and the last six eligible app deliveries from retained metadata. Record source IDs and attempts, tree, event, UTC endpoints, job outcomes, cancellations and retry history. Deduplicate inherited jobs within a run by lane, step intervals and job times. Flag ambiguous overlaps. Sum distinct job seconds across parallel jobs for occupancy and subtract endpoints for elapsed time. Separate simulator, signing, owner waits and Apple processing. Report missing endpoints and denominators. Never infer billing or tester availability from a green run.

Use a separate temporary read-only hosted measurement workflow on the develop PR. Run only the reviewed candidate with synthetic inputs, pinned actions, no persistent checkout credentials, caches, environment or secrets. Verify app, test, dependency and project inputs against the starting tree. Retain the existing unconditional checks. For each lane collect three independent cold jobs with clean build data and isolated simulators. Repeat once within each job with the same build data and simulator for a paired warm sample. Keep these measurements separate from historical uninstrumented timings.

Match the Funraid Debug scheme and existing toolchains. On Xcode 26.6 use the highest available iOS 26 iPhone simulator, preferring 17e, for DockerClientTests and ActionButtonStyleTests followed by the full suite. On Xcode 27.2 (27B52) use SDK and runtime 27.2 and iPhone 17e for the full suite. Record runner image, SDK, device and runtime build. Replace mismatched or incomplete pairs and retain failure records. Measure cold and warm at the lane level since the 26 full suite follows targeted tests.

## Acceptance and recovery

Compare each separate coverage-enabled result bundle with a reviewed inventory derived from PR 94 case logs, the shared scheme and test sources. Resolve any missing historical identities by independent execution on the frozen source. Require enabled FunraidTests, exact case IDs and multiplicities, successful outcomes, per-case durations and both ActionButtons-Standard.png and ActionButtons-Accessibility.png from each targeted run. Record image digests and inspect both sizes. Extract per-file line and function hits with xccov, retaining executable and covered sets, including zero-hit entries. Compare like toolchains and phases and explain variation before accepting. Preserve existing assertions and check permissions, refresh, recovery and Docker behavior explicitly.

Keep raw bundles private. Export only sanitized measurements and synthetic screenshots. Record the reviewed commit, run links, inventory, coverage and cost tables, rule trials, gaps and reviewer decision. Independent fixtures must expose a missing class even at equal counts, a disabled target and a cancelled job even with partial results. Any unresolved gap blocks step 2. Remove temporary instrumentation through review while preserving original CI and protections. Continue through develop until trunk bootstrap.

## Alternatives and limits

A required status now could lock out repairs before a trusted publisher exists. A second approval would block the sole contributor. Local simulator runs provide an independent check over SSH but cannot establish hosted runner costs. Permanent coverage instrumentation would change normal timings and retain unnecessary data. The temporary workflow costs six extra Mac jobs before retries. Three pairs per lane establish a baseline only. Keep later comparisons separate when toolchains or workloads differ.
