# Retire Gitflow after internal delivery

[Run 52079620270](https://github.com/jasontfox/funraid/actions/runs/52079620270) verified 0.25.2 (1100), notes and internal group access. The testflight environment allows only main. Preserve protected develop, historical workflow revisions, releases and tags. This is a policy change without release intent.

## Current behavior and decision

The two active workflows already implement the main PR and explicit delivery path plus the protected status publisher. All five dispatch inputs are required by the current protocol or its optional source lookup. Keep their paths, identities and triggers. The standalone simulator workflow and promotion triggers are gone.

Remove the obsolete develop push proof path in recording, validation and source reconstruction. Preserve trusted main dispatch proof validation and both original PR simulator lanes. Keep the current dispatch checks, including owner, protected ref, rehearsal, prior upload and switch. Rerunning old develop work cannot enter the main-only environment. A merge, PR or tag cannot dispatch delivery.

Retire the release branch naming exception for documentation changes. Apply the same strict file, base, head and policy checks to every branch. Preserve protection checks on main and develop. No rule relaxation, credentials, app changes or CI permissions are required.

## Acceptance and recovery

Challenge obsolete proofs, missing controls, unrelated refs and old reruns offline. Verify both fresh simulator lanes and required status at the acknowledged head before a merge commit. Confirm main-only signing again after merge. Inventory all refs and worktrees before cleanup. Keep uncertain, checked-out and unique work. Delete only verified merged, unused tips with an exact lease. A moved tip stops deletion. Revert regressions through a protected PR and retain signing restrictions.
