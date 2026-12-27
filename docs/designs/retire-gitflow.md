# Retire Gitflow after internal delivery

[Run 52079620270](https://github.com/jasontfox/funraid/actions/runs/52079620270) verified 0.25.2 (1100), notes and internal group access. The testflight environment allows only main. Preserve protected develop, historical workflow revisions, releases and tags. This is a policy change without release intent.

## Current behavior and decision

The two active workflows already implement the main PR and explicit delivery path plus the protected status publisher. All five dispatch inputs are required by the current protocol or its optional source lookup. Keep their paths, identities and triggers. The standalone simulator workflow and promotion triggers are gone.

Remove the obsolete develop push proof path in recording, validation and source reconstruction. Preserve trusted main dispatch proof validation and both original PR simulator lanes. Keep the current dispatch checks, including owner, protected ref, rehearsal, prior upload and switch. Rerunning old develop work cannot enter the main-only environment. A merge, PR or tag cannot dispatch delivery.

Retire the release branch naming exception for documentation changes. Apply the same strict file, base, head and policy checks to every branch. Preserve protection checks on main and develop. No rule relaxation, credentials, app changes or CI permissions are required.

## Acceptance and recovery

Challenge obsolete proofs, missing controls, unrelated refs and old reruns offline. Verify both fresh simulator lanes and required status at the acknowledged head before a merge commit. Confirm main-only signing again after merge. Inventory all refs and worktrees before cleanup. Keep uncertain, checked-out and unique work. Delete only verified merged, unused tips with an exact lease. A moved tip stops deletion. Revert regressions through a protected PR and retain signing restrictions.

Before and after merge read the testflight environment and all deployment policies. Require custom branch mode with exactly one branch main, excluding develop and all tags. Stop on drift. Record each local and remote ref disposition. Preserve detached, dirty, checked-out, unmerged and open PR work including dependent branches. Recheck surviving history and local and remote absence after each deletion.

## Detailed Implementation Plan

1. Modify .github/scripts/evidence.py, verify_evidence.py and shadow_proof.py to allow only PRs and protected main workflow dispatch in both lanes. Reject push even when reading earlier artifacts. Retain PR checkout and exact parent validation, current job identity and reviewed policy behavior. Modify .github/scripts/ci_gate.py to remove only the release prefix exception from docs_eligible.
2. In parallel, modify the test_evidence_current.py, test_evidence_shadow_proof.py, test_evidence_verifier.py and test_evidence_gate.py fixtures in .github/scripts as needed. Move positive push scenarios to valid current events. Preserve all negative checks and explicitly challenge legacy events and release-prefixed docs. A separate worker audits local and remote tips, PR dependencies and active worktrees and simulates advanced tips, squash and unmerged cases in isolation.
3. Run the full offline evidence suite and inspect policy diff. Submit one owner PR with the exact head acknowledgement. Verify both fresh simulator jobs, publisher and required status for that head. Use a merge commit with the same head and current base. Fetch, verify ancestry, tree and effective environment. Recheck dependencies and delete only unused merged refs with lease guards. Record surviving history and exceptions in the local theme. No delivery dispatch.


Include test_evidence.py and test_evidence_shadow.py in the fixture audit. Explicitly reject historical develop push attempts and reruns in both lanes. Confirm these refs cannot access the main-only environment using the policy readbacks above. Never dispatch an old signing job as a test.
