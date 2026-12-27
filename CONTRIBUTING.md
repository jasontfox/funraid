# Contributing to Funraid

Fetch `origin` and branch from current `origin/main`. Use `feature/<name>` for a feature or guide update, such as `feature/storage-summary`, and `hotfix/<name>` for an urgent fix, such as `hotfix/connection-timeout`. Open one PR to `main`. Follow the [iteration checkpoints](docs/feature-iteration-plan.md) and [branch rules](ARCHITECTURE.md#branches).

## PR evidence

Describe the change, tests and remaining gaps. For an intended release, include the version and What to Test. Use synthetic fixtures in CI and explicitly authorized servers for live checks.

- Use the PR's `Funraid / protected simulator` status to open the latest protected publisher run. Confirm success on the exact current head. Follow its links to the candidate attempt and verify the tested merge parents, tree and available evidence for both iOS 26 and iOS 27. Missing evidence, a failed latest attempt, or a moved base or head blocks the merge until the candidate is current and green again.
- Only a nonempty diff limited to regular mode `100644` Markdown in root `README.md`, root `CONTRIBUTING.md` or lower-case top-level files matching `docs/designs/[a-z0-9][a-z0-9-]*.md` can qualify for the prose exemption. Check every path, including both sides of a rename. Confirm the successful exemption marker and both simulator jobs skipped, with the protected publisher still green. Mixed changes and releases require simulator proof.
- Policy changes include additions, removals, mode changes and edits to workflows, actions, scripts, tests, fixtures, the evidence inventory and Xcode project settings or shared schemes. The policy comparison allows changes limited to the app version or build number when the two configurations still agree. For policy changes, the owner reviews the candidate and puts exactly one line `CI policy reviewed: <sha>` in the PR body, substituting the full current lowercase head SHA. Replace the line and review again after a new push. Require fresh hosted proof for both simulator lanes.

## Merge and delivery

Use a merge commit. Before merging, recheck the PR head, current base, tested merge tree and protected status. Fetch after merging and verify the remote merge parents and tree against the reviewed candidate. Follow the [branch cleanup rules](ARCHITECTURE.md#branches).

Publication and live internal TestFlight delivery each require owner authorization. Follow the [internal TestFlight guide](docs/internal-testflight.md) for annotated tags, GitHub source releases, rehearsal, delivery, and recovery from failed notes.
