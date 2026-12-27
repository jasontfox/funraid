# Offline runner timing comparison

The 18 recorded job rows for [PR #137](https://github.com/jasontfox/funraid/pull/137) came from the Actions jobs API for run 52125920441 with `filter=all`. For acquired jobs, queue is started minus created and execution is completed minus started. For cancelled jobs with runner ID zero, timeout is completed minus created and execution is zero. Times below are seconds. Both TestFlight jobs were skipped on every attempt.

| Attempt | Selector queue + execution | iOS 26 job, queue + execution | iOS 27 job, queue + execution | Gate queue + execution | Total residual |
| --- | ---: | --- | --- | ---: | ---: |
| 1 | 7 + 76 | [161181842287](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161181842287), timeout 900 | [161181842357](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161181842357), 303 + 520 | 18 + 10 | 142 |
| 2 | 8 + 57 | [161188608366](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161188608366), 2 + 501 | [161188608365](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161188608365), timeout 901 | 6 + 9 | 100 |
| 3 | 6 + 50 | [161195233336](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161195233336), 603 + 596 | [161195233351](https://github.com/jasontfox/funraid/actions/runs/52125920441/job/161195233351), 604 + 485 | 5 + 10 | 102 |

The comparison allocates residuals as 1042−900, 1001−901, and 1301−1199 to reproduce the worksheet total of 3344 seconds. GitHub PR creation at 14:53:39 UTC and successful status creation at 15:49:21 UTC give 3342 seconds. The [publisher job](https://github.com/jasontfox/funraid/actions/runs/52132791157) finished at 15:49:23 UTC, matching the worksheet endpoint. Selector and gate account for 111, 80, and 71 seconds of those residuals. The remaining 31, 20, and 31 seconds bundle transitions, publication or attribution offsets under this allocation. The first two gate-completion-to-next-selector-created gaps in the job records are 28 and 20 seconds. The recipe applies each fixed residual as a proxy even if a projected attempt is terminal. It adds no second manual transition charge. Actual owner turnaround, publication and verification time can differ, especially for reopen. The simulator timings exclude signing and delivery.

## Assumptions

- Each tuple lists queue delays in iOS 26, iOS 27 order. `X900` and `X901` are nonassignment observations, with no execution. Successful lanes use 501 and 520 seconds in the first two attempts and 596 and 485 in the third. The reverse case swaps queue slots and timeout identities while keeping runtime durations lane-specific.
- `full` reruns both jobs after timeout. `reopen` requests just the missing lane once after an eligible single-lane miss. If both lanes missed on the initial attempt, it uses full retries. An eligible reopen that times out ends blocking. `subset` and `same-run` show the favorable timing of single-lane recovery as a projection only. They share its scheduling and fallback assumptions to isolate the cost of preserving proof. The current exact-attempt gate rejects native subset and the #137 earlier artifacts were unavailable for same-run reuse. No protected approval time is established for these projected recovery paths.
- `serial` takes the earliest available opportunity from either lane each attempt and runs both suites on that Mac, with zero extra setup. That assumes one assignment opportunity can serve the other runtime, which requires parity work. When neither lane has an opportunity, it waits through the larger timeout. `pool` replaces each scenario's queues with two immediately available slots using the same suite runtimes. Both are timing-only projections.
- Acquired minutes sum simulator execution seconds divided by 60. Duplicate starts count starts beyond the first for each parallel lane, or beyond the first physical Mac start in serial. Manual retries count owner transitions after the initial attempt. The completion time measures the last modeled protected decision, including a blocking decision if the attempt budget is exhausted. Inputs represent availability scenarios and carry no probability or guarantee about hosted queues.

## Executable comparison

From the root of a disposable local clone, run the existing evidence suite and extract the fenced Python block. The suite requires Git metadata for its fixtures. The output columns are variant, scenario, queue inputs, decision, seconds, Mac minutes, duplicate starts and manual retries. `pass` denotes a timing outcome conditioned on sufficient proof. `unsupported` marks a projected recovery for which protected approval is unestablished.

```sh
python3 -B -m unittest discover -s .github/scripts -p 'test_evidence*.py'
sed -n '/^```python$/,/^```$/p' docs/designs/runner-timing.md |
  sed '1d;$d' | PYTHONPATH=.github/scripts python3 -B -
```

The suite passed 182 tests in the disposable clone. The timing block passed its assertions and printed all 36 variant and scenario rows plus both queue sensitivity sweeps.

```python
from collections import Counter


TIMEOUT = {None: 900, -1: 901}
OVERHEAD = (142, 100, 102)
EXECUTION = ((501, 520), (501, 520), (596, 485))
ALTERNATING = ((None, 303), (2, -1), (603, 604))
SCENARIOS = {
    "healthy": ((0, 0),),
    "one-miss": ((None, 303), (2, 0)),
    "alternating": ALTERNATING,
    "reverse": tuple(pair[::-1] for pair in ALTERNATING),
    "both-miss": ((None, None), (0, 0)),
    "repeat": ((None, 303), (None, 0), (None, 0)),
}


def measure(variant, queues):
    requested = (0, 1)
    starts = Counter()
    elapsed = mac_seconds = 0
    used_queues = []
    recovering = False
    decision = "block"
    for attempt, queue in enumerate(queues[:3]):
        execution = EXECUTION[attempt]
        if variant == "pool":
            queue = (0, 0)
        used_queues.append(tuple(queue[lane] if lane in requested else "."
                                 for lane in (0, 1)))
        acquired = [lane for lane in requested if queue[lane] not in TIMEOUT]
        missed = [lane for lane in requested if queue[lane] in TIMEOUT]
        if variant == "serial" and acquired:
            duration = min(queue[lane] for lane in acquired) + sum(execution)
            mac_seconds += sum(execution)
            starts["serial"] += 1
            missed = []
        else:
            durations = [TIMEOUT[queue[lane]] for lane in missed]
            durations += [queue[lane] + execution[lane] for lane in acquired]
            duration = max(durations)
            mac_seconds += sum(execution[lane] for lane in acquired)
            starts.update(acquired)
        elapsed += duration + OVERHEAD[attempt]
        if not missed:
            decision = "pass"
            if recovering and variant in ("subset", "same-run"):
                decision = "unsupported"
            break
        if recovering:
            if variant in ("subset", "same-run"):
                decision = "unsupported"
            break
        if attempt == 0 and len(missed) == 1 and variant in (
            "subset", "same-run", "reopen"
        ):
            requested = tuple(missed)
            recovering = True
    duplicates = sum(count - 1 for count in starts.values())
    return decision, elapsed, mac_seconds, duplicates, attempt, used_queues


def show(variant, scenario, queues):
    decision, elapsed, mac_seconds, duplicates, retries, used_queues = measure(
        variant, queues
    )
    rendered = " ".join(
        "(" + ",".join(
            f"X{TIMEOUT[delay]}" if delay in TIMEOUT else str(delay)
            for delay in pair
        ) + ")" for pair in used_queues
    )
    print(f"{variant} {scenario} {rendered} {decision} "
          f"{elapsed} {mac_seconds / 60:.2f} {duplicates} {retries}")


assert measure("full", ALTERNATING)[:5] == ("pass", 3344, 2102, 2, 2)
assert measure("full", SCENARIOS["reverse"])[:5] == ("pass", 3345, 2102, 2, 2)
assert measure("reopen", ALTERNATING)[:5] == ("pass", 1645, 1021, 0, 1)
assert measure("reopen", SCENARIOS["reverse"])[:5] == ("pass", 1664, 1021, 0, 1)
assert measure("reopen", SCENARIOS["repeat"])[:5] == ("block", 2042, 520, 0, 1)
assert measure("full", SCENARIOS["repeat"])[:5] == ("block", 3044, 1525, 2, 2)
assert measure("reopen", SCENARIOS["both-miss"]) == measure(
    "full", SCENARIOS["both-miss"]
)
assert measure("subset", ALTERNATING)[0] == "unsupported"
assert measure("same-run", ALTERNATING)[0] == "unsupported"

for variant in ("full", "subset", "same-run", "reopen", "serial", "pool"):
    for scenario, queues in SCENARIOS.items():
        show(variant, scenario, queues)

for slower_lane, runtime in enumerate(EXECUTION[0]):
    print(f"sensitivity iOS {26 + slower_lane}: queue parallel serial")
    for delay in (0, 300, 600, 899):
        queue = (delay, 0) if slower_lane == 0 else (0, delay)
        parallel = measure("full", (queue,))[1]
        serial = measure("serial", (queue,))[1]
        assert serial == 1163
        assert (parallel > serial) == (delay > 1021 - runtime)
        print(delay, parallel, serial)
```

## Interpretation

In the observed order, full retry used 35.03 acquired Mac minutes and four starts, with two duplicate starts and two owner retries. Reopen projects 1645 seconds, 17.02 Mac minutes, two starts and one retry if the missing lane acquires at attempt 2's recorded queue and the original sibling proof verifies. In reverse order the equivalent projection is 1664 seconds. With repeated misses, reopen ends blocking after 2042 seconds and one retry. Full retry ends blocking after 3044 seconds and two retries. Both missing on the first attempt offers no reusable proof, so both use the same full retry cost.

With immediate assignments, parallel takes 662 seconds and serial takes 1163 seconds with either runtime order. Serial breaks even when the slower queue reaches 520 seconds on iOS 26 or 501 seconds on iOS 27 while the peer is immediate. At a 300-second queue parallel still wins. At 600 and 899 seconds immediate serial wins under the zero-setup assumption. Each additional serial setup second raises the corresponding break-even queue by one second. A two-slot immediate alternate pool matches the healthy parallel time and avoids modeled retries, conditional on capacity and runtime parity.

The shorter #137 projection depends on using the recorded second-attempt queue for the missing lane, reusing the first passing job, and avoiding a third attempt. The observed third-attempt queues of 603 and 604 seconds represent exposure to delay. This record gives no estimate of how recovery changes assignment probability or queue duration.
