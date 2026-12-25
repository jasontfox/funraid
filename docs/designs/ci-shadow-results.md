# CI shadow observation results

## Offline preflight

The exact integrated revision `a423185d09cc4b938776e6a506a6afbb4aa59a61` passed all 55 evidence tests from clean detached checkouts on Linux with Python 3.15.3 and on macOS with Python 3.9.6 over direct SSH. Each checkout remained clean and was removed after verification. The suite includes 24 existing evidence tests, 20 observer tests, and 11 proof acquisition tests.

```sh
python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py'
```

| Fixture | Observed result |
| --- | --- |
| Identical tested trees across different commits and matching exact case and image results | Reuse, including a successful rerun whose job belongs to the verified attempt |
| Changed tree, empty history, or only newer or self-referential sources | Fresh |
| Missing, unusable, malformed, expired, oversized, or changed historical source | Fresh if no verified source remains |
| Source search response beyond the 20-run bound | Fresh |
| Case or screenshot digest disagreement | Reject |
| Missing or carried current job, cancellation, fork, wrong workflow or stale attempt | Reject |
| Base moves or run attempt changes on final read, or test merge is missing | Reject |
| Missing, stale or duplicate policy acknowledgement, or drift from trusted main | Reject |
| Valid acknowledgement of a PR-base policy change with policy matching trusted main | Fresh |
| Eligible iOS 27 develop push | Verified current proof with Fresh when no source qualifies |
| Manual release PR observation | Both lanes evaluated with actual results unavailable. Changing either owner actor to a different account caused Reject |
| Unrelated or superseded completion | Ignored |
| Duplicate JSON keys, malformed metadata, nonliteral fetch ref, and oversized subprocess output | Acquisition rejected |

Inspection confirmed the observer requests only Actions, contents and pull request read permissions. It pins checkout to the immutable protected-main workflow revision, disables credential persistence, and supplies the GitHub token only to the observation step. Proof acquisition downloads bounded data into a private temporary directory. Git fetches use the fixed public repository with literal refs and no token. The observer reads Git objects and never checks out or executes candidate code. The simulator workflows remain unconditional. The prediction is advisory and grants no authority to merge, skip tests, sign or distribute builds.

## Hosted acceptance

The PR record will hold hosted evidence after deployment. Synthetic fixture results above establish the expected branches. The following live checks remain pending.

| Trial | Evidence to record in the PR |
| --- | --- |
| Integrate into develop and promote the observer through a non-delivering release PR to protected main | Implementation and promotion PRs, both independently verified simulator results for the integration candidate, and deployment revision |
| Reconcile protected main into develop with the same previously tested tree | Both hosted simulator jobs and both observer runs, tested tree, cutoff, selected prior jobs, exact case and image agreement, and each prediction with its reason |
| Disposable develop PR changing only prose in this document | Both fresh hosted jobs and observer runs, divergent tested tree, Fresh predictions with reasons, and closed trial ref disposition |
| Temporary release PR to main with an empty commit on an identical tested tree | Manual observer run, both lane decisions with current results and image comparison unavailable, independently established hosted results for the same tree, and closed trial ref disposition |
| Base moves before the final read | Record the offline fixture result as Reject and keep protected refs undisturbed |

For each live comparison attach the observer run and attempt, the tested tree, links to the current and selected prior jobs, and the exact prediction, actual result and reason from the summary. Record any discrepancy and its disposition before considering enforcement.

List completion and manual observations in the workflow page or through the CLI. Inspect the job summary on the linked run. The observation step also prints the summary lines to its log.

```sh
gh run list --repo jasontfox/funraid --workflow ci-shadow.yml --limit 20
gh run view "${observer_run_id}" --repo jasontfox/funraid --log
```

This sentence marks a disposable synthetic comparison for the CI shadow trial.
