# Offline runner comparison results

The evidence suite passed 182 tests in a disposable clone of `5876ed9e654aba3b63b3f1f768226b3983c8d775`. The evidence fixtures require a Git checkout with objects available. The proof scenarios and timing inputs are in the companion recipes. [Proof replay](runner-replay.md) · [Timing comparison](runner-timing.md)

## Timing and proof outcomes

Queue pairs are iOS 26 then iOS 27, in seconds. `X900` and `X901` are timeouts and `·` indicates a lane was not requested. A blocking time is the end of the modeled attempt budget. The clock includes fixed selector, gate and transition residuals of 142, 100 and 102 seconds. Mac minutes include simulator work only. Serial and pool are timing-only projections whose proof parity is unverified.

| Variant | Scenario | Queue pairs used | Modeled outcome | Seconds | Mac minutes | Duplicate starts | Manual retries |
| --- | --- | --- | --- | ---: | ---: | ---: | ---: |
| full, reopen, subset, same-run | healthy | (0,0) | pass on the fresh path | 662 | 17.02 | 0 | 0 |
| full | one-miss | (X900,303) (2,0) | pass | 1662 | 25.68 | 1 | 1 |
| reopen | one-miss | (X900,303) (2,·) | pass with eligible proof | 1645 | 17.02 | 0 | 1 |
| subset, same-run | one-miss | (X900,303) (2,·) | unsupported recovery projection | 1645 | 17.02 | 0 | 1 |
| full | alternating | (X900,303) (2,X901) (603,604) | pass | 3344 | 35.03 | 2 | 2 |
| reopen | alternating | (X900,303) (2,·) | pass with eligible proof | 1645 | 17.02 | 0 | 1 |
| subset, same-run | alternating | (X900,303) (2,·) | unsupported recovery projection | 1645 | 17.02 | 0 | 1 |
| full | reverse | (303,X900) (X901,2) (604,603) | pass | 3345 | 35.03 | 2 | 2 |
| reopen | reverse | (303,X900) (·,2) | pass with eligible proof | 1664 | 17.02 | 0 | 1 |
| subset, same-run | reverse | (303,X900) (·,2) | unsupported recovery projection | 1664 | 17.02 | 0 | 1 |
| full, reopen, subset, same-run | both-miss | (X900,X900) (0,0) | pass on full retry | 1662 | 17.02 | 0 | 1 |
| full | repeat | (X900,303) (X900,0) (X900,0) | block | 3044 | 25.42 | 2 | 2 |
| reopen | repeat | (X900,303) (X900,·) | block | 2042 | 8.67 | 0 | 1 |
| subset, same-run | repeat | (X900,303) (X900,·) | unsupported recovery projection | 2042 | 8.67 | 0 | 1 |
| serial | healthy | (0,0) | timing-only pass | 1163 | 17.02 | 0 | 0 |
| serial | one-miss, alternating, repeat | (X900,303) | timing-only pass | 1466 | 17.02 | 0 | 0 |
| serial | reverse | (303,X900) | timing-only pass | 1466 | 17.02 | 0 | 0 |
| serial | both-miss | (X900,X900) (0,0) | timing-only pass | 2163 | 17.02 | 0 | 1 |
| pool | all six scenarios | (0,0) | timing-only pass | 662 | 17.02 | 0 | 0 |

The subset and same-run seconds give the projected cost of one narrow attempt under identical queues. The projections establish no time to protected approval. The serial queue pairs represent assignment opportunities for one Mac if it can run both suites. The pool model assumes two immediate slots with identical suite runtimes.

| Slower lane queue | Parallel, iOS 26 slower | Parallel, iOS 27 slower | Immediate serial |
| ---: | ---: | ---: | ---: |
| 0 | 662 | 662 | 1163 |
| 300 | 943 | 962 | 1163 |
| 600 | 1243 | 1262 | 1163 |
| 899 | 1542 | 1561 | 1163 |

The immediate serial path with zero setup breaks even at an iOS 26 queue of 520 seconds or an iOS 27 queue of 501 seconds, with the other queue at zero. The alternating reopen projection saves two starts and one retry relative to the measured full retry under the modeled second-attempt queue and verified original proof. The 603- and 604-second third-attempt queues are an exposure. One record gives no estimate of how close and reopen affects acquisition probability or latency. The projected times also reuse full-retry overhead. The timing worksheet uses 3344 seconds for the observed full-retry order, two seconds longer than the observed PR-creation-to-status interval of 3342 seconds.

## Proof replay

The proof replay uses a modeled recovery adapter, the existing archive verifier with synthetic transport, and unchanged gate and publisher control tests. The historical artifact-availability observations are inputs. The archive controls check both complete suite inventories, the iOS 26 targeted inventory, both required screenshots, exact tooling, and archive integrity. A synthetic second run ID, `52125920442`, identifies the fresh job in the reopen projection. The reverse case also reorders historical job fixtures. The replay asserts exact per-origin canonical links and prints the historical input links separately.

| Variant | Scenario | Expected / actual | Passing jobs in iOS 26, iOS 27 order or blocking reason |
| --- | --- | --- | --- |
| full | healthy, one-miss, both-miss | passing / passing | 161195233336, 161195233351 (sanitized fresh fixture IDs) |
| full | alternating, reverse | passing / passing | 161195233336, 161195233351 |
| full | repeat | blocking / blocking | No passing pair after three attempts |
| reopen | healthy, both-miss | passing / passing | 161195233336, 161195233351 on the fresh path |
| reopen | alternating selection | one lane / one lane | Retained 161181842357 and requested iOS 26 |
| reopen | reverse selection | one lane / one lane | Retained 161188608366 and requested iOS 27 |
| reopen | one-miss, alternating | passing / passing | `52125920442.1.161188608366`, `52125920441.1.161181842357` |
| reopen | reverse | passing / passing | `52125920441.1.161188608366`, `52125920442.1.161181842357` |
| reopen | both-miss selection | fresh / fresh | Both lane jobs required |
| reopen | repeat | blocking / blocking | Recovery job did not complete successfully |
| full, reopen | test-failure | blocking / blocking | Acquired test failure, proof-only scenario |
| subset | one-miss, alternating, reverse, repeat | blocking / blocking | Gate rejected carried job identity |
| same-run | one-miss, alternating, reverse, repeat | blocking / blocking | Source archives unavailable. Reverse uses IDs 17983423605 and 17982989141. The other cases use 17983735929. |

See the [recorded third attempt](https://github.com/jasontfox/funraid/actions/runs/52125920441/attempts/3) for the full-retry jobs. The retained fixture identities in the two orientations come from the recorded [iOS 27 job](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161181842357) and [iOS 26 job](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161188608366).

### Proof-only rejection cases

| Reopen mutation | Expected / actual at selection | Expected / actual at publication | Observed rejection |
| --- | --- | --- | --- |
| Wrong repository or workflow, ordered parent change, different tree, different policy | fresh / fresh | blocking / blocking | Candidate identity changed |
| Wrong reopen PR or owner, wrong run actor, second reopen, or conflicting newer run | fresh / fresh | blocking / blocking | Reopen attribution or related run history failed |
| Current attempt superseded, missing merge object, earlier current time, or preexisting passing status | fresh / fresh | blocking / blocking | Attempt, merge availability, or publication order failed |
| Missing, expired, tampered, ambiguous, or stale source archive, or wrong toolchain | fresh / fresh | blocking / blocking | Source archive verification failed |
| Missing screenshots | — | blocking / blocking | Source archive verification failed |
| Source attempt superseded | — | blocking / blocking | Source attempt identity failed |
| Cancelled job with acquired runner or executed steps, or missing canonical check | — | blocking / blocking | Nonassignment identity failed |
| Wrong lane, forged job URL, missing or duplicate job, or fresh success without runner or steps | — | blocking / blocking | Job identity or fresh job validation failed |

All blocking publication cases returned zero passing job IDs. A policy change used the two-fresh-lane path at selection. Existing publisher controls passed on an older event, a superseded attempt, a reused source superseded before publication, and an unsuccessful current run. They use mocked transport and exercise the current publisher. The reopen adapter uses modeled event and PR records. Live GitHub attribution, source artifact availability after reopen, and publication behavior under a race remain unverified.

## Reproduction

Run from a disposable local clone with both recipe files copied into `docs/designs`. Each recipe has one Python block.

```sh
python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py'
for recipe in replay timing; do
  sed -n '/^```python$/,/^```$/p' "docs/designs/runner-$recipe.md" |
    sed '1d;$d' | PYTHONPATH=.github/scripts python3 -B - || exit 1
done
```

The replay passed 11 existing controls and emitted 76 matching proof rows. Independent mutations also blocked forged cancellation and retained-job URLs and a successful job with no runner. The timing recipe produced 36 variant and scenario rows and eight sensitivity points. Independent calculations from the recorded queues, execution times, and residuals matched the recipe.
