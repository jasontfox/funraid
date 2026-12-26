# CI evidence verification results

## Simulator workflow consolidation on December 25, 2026

Internal TestFlight (workflow ID `456963401`, path `.github/workflows/internal-testflight.yml`) supersedes the standalone iOS 26 workflow in the historical results and collection procedure below. Its iOS 26 job is `test26` (Integrated iOS 26 simulator tests), and its iOS 27 job is `test` (iOS simulator tests).

For a pull request into develop, collect two current proofs from the same workflow run and attempt using each job's own log and artifacts. A develop push supplies only the current iOS 27 proof. A manual promotion observation compares two historical sources, one per lane, without a current proof. [Simulator parity design](ci-simulator-parity.md)

## Hosted acceptance

On December 25, 2026, an independent operator verified both hosted simulator workflows for PR #99 using the reviewed verifier at candidate `29e258e078d5f7acf84f53f55363b7df73bb08de`. GitHub's test merge was `02f0ee8dbce199d7ff14eaba75ebd4fa4782a701`, with ordered parents `11304412c7493505fb3edd5003e507064f028f2f` and the candidate SHA. The tree was `c105d687d15327d92d1ab356fc35654a7f09e577`. Both offline CLI invocations exited 0. Fresh authenticated reads confirmed the same PR, remote refs, runs and attempts after verification. [PR #99](https://github.com/jasontfox/funraid/pull/99)

| Workflow | Verified execution | Exact passing baseline IDs | Evidence artifact |
| --- | --- | --- | --- |
| iOS 26 | [Run 51845034409, attempt 2](https://github.com/jasontfox/funraid/actions/runs/51845034409/attempts/2), [job 160290478487](https://github.com/jasontfox/funraid/actions/runs/51845034409/job/160290478487) | 221 full and 50 targeted | [17873110930](https://github.com/jasontfox/funraid/actions/runs/51845034409/artifacts/17873110930) |
| iOS 27 | [Run 51845034446, attempt 1](https://github.com/jasontfox/funraid/actions/runs/51845034446/attempts/1), [job 160284408393](https://github.com/jasontfox/funraid/actions/runs/51845034446/job/160284408393) | 221 full | [17871917441](https://github.com/jasontfox/funraid/actions/runs/51845034446/artifacts/17871917441) |

The iOS 26 attempt 1 job was cancelled with runner ID 0 and no execution steps. GitHub annotated a hosted runner acquisition failure and a macOS arm64 capacity notice. The fresh second attempt acquired a runner and completed both suites. [iOS 26 attempt 1](https://github.com/jasontfox/funraid/actions/runs/51845034409/attempts/1)

Both iOS 26 PNGs were byte-identical to the historical images. The Standard image was 960 × 1113 with SHA-256 `ea62f18f54f3a73b8fab1afc6020e198bc03856ac96d21a1d646733c5baaffa6`. Accessibility was 960 × 2376 with SHA-256 `6daeb93b19ae80fdb8ae6d343c8fa46be46e9289bf5000574ab2524a697a0b26`. [Verified screenshot artifact](https://github.com/jasontfox/funraid/actions/runs/51845034409/artifacts/17872712138), [baseline results](ci-baseline-results.md)

Selected manifest fields from the verified archives

| Field | iOS 26 | iOS 27 |
| --- | --- | --- |
| `schema` | 1 | 1 |
| `event` | `pull_request` | `pull_request` |
| `environment.runner_image` | `macos26` | `macos27` |
| `environment.runner_image_version` | `20261215.0569.1` | `20261216.0451.1` |
| `environment.xcode` and `xcode_build` | 26.6, `17F113` | 27.2, `27B52` |
| `environment.simulator_device` | `iPhone-17e` | `iPhone-17e` |
| `environment.simulator_runtime` and `simulator_runtime_build` | 26.5, `23F77` | 27.2, `24B8117` |

Both archives recorded the test merge and tree above, policy SHA-256 `1b4f76ead55cd3db2ce23510deae3cac745f9379f99dd32ad85d42abe97d5970` and fixtures SHA-256 `957e1a7c30ce74828561d2ed00f7fae6714a22cac35e355006d92acf84d017e2`.

## Local and fixture verification

The local simulator exercise used recorder revision `b98c900` on an isolated Mac with Xcode 27.3 (`27C47`) and SDK 27.3. The iOS 26 targeted suite, PNG export and full suite exited 0. The iOS 27 full suite also exited 0. Parsing found the same 50 targeted and 221 full passing IDs on iOS 26 and 221 full passing IDs on iOS 27. The local PNG digests matched the baseline. Both recorder invocations exited 1 because the measured local image and toolchain did not match the approved hosted environment.

The complete 24-test evidence suite passed on Linux and on macOS with Python 3.9.6 at `29e258e078d5f7acf84f53f55363b7df73bb08de`. On the recorder revision, actionlint 1.7.12 passed both workflows with exclusions for the existing runner labels and unsupported `concurrency.queue` syntax. Checkout and artifact upload actions use full commit SHA pins. The iOS 26 full-suite guard checks cancellation and simulator selection, so a targeted test or screenshot failure leaves the full suite eligible. Record and upload steps require success.

| Challenge | Outcome |
| --- | --- |
| Complete synthetic records for supported PR, push and dispatch lanes | Accepted |
| Wrong Git merge parent order, checkout SHA, workflow or run identity | Rejected |
| Non-hosted runner, carried job, incomplete API counts, or skipped, duplicate, reordered or missing steps | Rejected |
| Artifact identity or upload mismatch, expiry, retention or attempt time violation | Rejected |
| Changed environment, skipped or duplicate cases, and malformed results | Rejected |
| Missing PNG, wrong PNG signature or digest | Rejected |
| Missing or duplicate screenshot attachment during workflow export | Rejected |
| Damaged ZIP or CRC, duplicate or unexpected entries, traversal, special files, encryption or oversize | Rejected |
| Duplicate JSON keys or nonfinite values | Rejected |
| Malformed CLI inputs | Nonzero exit with a sanitized error |

## Private collection and offline verification

Run these commands from a reviewed checkout with an authenticated GitHub CLI and GitHub Git access. Set the PR and run IDs to the current candidate. The initial example uses the verified runs above. The operator obtains the records directly from GitHub over authenticated HTTPS, keeps downloads private and invokes the verifier from the reviewed checkout with a credential-free environment. The verifier evaluates the acquired records and Git objects offline.

```bash
set -euo pipefail
umask 077
repo=jasontfox/funraid
pr=99
run26=51845034409
run27=51845034446
private=$(mktemp -d)
ref="refs/pull/$pr/merge"

api() {
  gh api --hostname github.com --allow-escape-sequences "repos/$repo/$1" \
    > "$2" 2> "$2.stderr"
}

api "pulls/$pr" "$private/pr-before.json"
read -r base head merge < <(jq -r '[.base.sha, .head.sha, .merge_commit_sha] | @tsv' "$private/pr-before.json")

git fetch --no-tags "https://github.com/$repo.git" "$ref"
test "$(git rev-parse FETCH_HEAD)" = "$merge"
test "$(git rev-list --parents -1 "$merge")" = "$merge $base $head"
test "$(git ls-remote "https://github.com/$repo.git" "$ref" | cut -f1)" = "$merge"

collect() {
  local lane=$1 run=$2 job_name=$3 dir attempt job artifact result=0
  dir="$private/$lane"
  mkdir "$dir"
  api "actions/runs/$run" "$dir/run.json"
  attempt=$(jq -er '.run_attempt' "$dir/run.json")
  api "actions/runs/$run/attempts/$attempt/jobs?per_page=100" "$dir/jobs.json"
  job=$(jq -er --arg name "$job_name" \
    '[.jobs[] | select(.name == $name)] | if length == 1 then .[0].id else error("job count") end' \
    "$dir/jobs.json")
  api "check-runs/$job" "$dir/check-run.json"
  api "actions/jobs/$job/logs" "$dir/job.log"
  api "actions/runs/$run/artifacts?per_page=100" "$dir/artifacts.json"
  artifact=$(jq -er --arg name "simulator-$lane-$attempt" \
    '[.artifacts[] | select(.name == $name)] | if length == 1 then .[0].id else error("artifact count") end' \
    "$dir/artifacts.json")
  api "actions/artifacts/$artifact/zip" "$dir/evidence.zip"
  if [ "$lane" = 26 ]; then
    artifact=$(jq -er --arg name "ios-26-action-buttons-$attempt" \
      '[.artifacts[] | select(.name == $name)] | if length == 1 then .[0].id else error("artifact count") end' \
      "$dir/artifacts.json")
    api "actions/artifacts/$artifact/zip" "$dir/images.zip"
  fi
  env -i PATH="$PATH" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    python3 -B .github/scripts/verify_evidence.py "$lane" "$merge" "$dir" \
    --base "$base" --head "$head" > "$dir/verification.txt" 2>&1 || result=$?
  printf '%s\n' "$result" > "$dir/verification.exit"
  test "$result" -eq 0
  api "actions/runs/$run" "$dir/run-after.json"
  diff -q "$dir/run.json" "$dir/run-after.json"
}

collect 26 "$run26" 'iOS 26 simulator tests'
collect 27 "$run27" 'iOS simulator tests'
api "pulls/$pr" "$private/pr-after.json"
identity='[.state, .base.repo.id, .base.repo.owner.id, .base.ref, .base.sha,
           .head.repo.id, .head.repo.owner.id, .head.ref, .head.sha, .merge_commit_sha]'
diff -q <(jq -c "$identity" "$private/pr-before.json") <(jq -c "$identity" "$private/pr-after.json")
test "$(git ls-remote "https://github.com/$repo.git" "$ref" | cut -f1)" = "$merge"
for side in base head; do
  branch=$(jq -er --arg side "$side" '.[$side].ref' "$private/pr-after.json")
  sha=$(jq -er --arg side "$side" '.[$side].sha' "$private/pr-after.json")
  test "$(git ls-remote "https://github.com/$repo.git" "refs/heads/$branch" | cut -f1)" = "$sha"
done
```

Check the PR is open and both sides belong to repository ID `1485204703` and owner ID `4161622`. Check each run's PR association when present and its head branch, and tie the corresponding GitHub Actions check-run to the same head, job URL and check-suite ID. The offline verifier validates complete API response counts, latest attempt identity from the run record, job and step provenance, checkout, artifact digests and expiry. Compare manifest case IDs with [the reviewed inventory](ci-baseline-cases.json) and both PNGs with the baseline images. Keep raw API records, logs and downloads private. [Collection requirements](ci-evidence.md)

Evidence applies to one fresh successful execution of each lane on the fetched test merge. Trust depends on the reviewed verifier, the operator's authenticated acquisition, and the GitHub-hosted execution and reporting. Expired artifacts, moving refs, reruns, changed toolchains and revised PR heads require fresh checks. The results support integrating the evidence mechanism. Future evidence reuse and rollout require separate review. The closeout revision is part of PR #99 and requires fresh verification of both hosted lanes before integration. [Final checks on PR #99](https://github.com/jasontfox/funraid/pull/99/checks)
