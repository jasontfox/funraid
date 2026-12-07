# Server Overview concepts brief

An administrator should be able to see how long the saved Unraid server has been running and get a current CPU and memory snapshot from Funraid. Keep server identity visible, use a dedicated read-only screen, and preserve the existing Storage and Docker views.

## Verified API behavior

The live server ran Unraid 7.4.1 with API 4.37.12. The development key and the key previously used to verify Docker denial both returned HTTP 200 with no GraphQL errors for separate uptime and metrics queries and for the combined screen query.

| Field | Live observation and display contract |
| --- | --- |
| `info.time` and `info.os.uptime` | Both were ISO timestamps. The second value was the boot time and stayed fixed as the elapsed uptime increased between requests. Compute uptime from the server's clock and boot time. [OS service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/info/os/os.service.ts) |
| `metrics.cpu.percentTotal` | A numeric percentage in the 0–100 range. Use the server's total load sample. [CPU service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/info/cpu/cpu.service.ts) |
| `metrics.memory.percentTotal` and `total` | The observed percentage matched 100 times the difference between total and available memory divided by total. The live server encoded the total byte count as an integer. Require positive total memory before displaying the percentage. [Memory service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/info/memory/memory.service.ts) |

The tagged resolvers require `INFO:READ_ANY`. The saved test keys both passed the overview read. An INFO-specific denial, null readings, invalid timestamps, and failures isolated to one field need synthetic fixtures. The tagged schema exposes the fields used in the plan. [Info resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/info/info.resolver.ts) · [Metrics resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/metrics/metrics.resolver.ts) · [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)

## Release boundary

Ship uptime, CPU usage, and memory usage for one saved server. Load on entry or manual refresh. Keep charts, polling, hardware details, and multiple saved profiles for later releases. Reuse the existing HTTPS connection and key. Use the existing key replacement form when the key cannot read server information. [Iteration plan](../../feature-iteration-plan.md)
