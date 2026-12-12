# Critic Review

The Design Critic, Structural, and Style Goldfish reviewed the feature specification against the local implementation plan, architecture, discovery evidence, and iteration workflow. The original review scope was lines 1–49. No reviewer reported a blocker.

## Findings and resolutions

| Reviewer | Severity | Finding | Resolution |
| --- | --- | --- | --- |
| Design Critic | Major | [Overview](../../funraid-server-description.md#overview) described the feature without explaining why an owner would edit the description. | State that the description records the server's purpose and that the owner can maintain it in Funraid. |
| Design Critic and Structural | Major | [Technical plan](../../funraid-server-description.md#technical-plan) proposed one design without evaluating alternatives required by the feature specification standard. | Compare using cached identity and using a fresh identity without an array-state check. Record the stale-write risks of both. [Alternatives considered](../../funraid-server-description.md#alternatives-considered) |
| Design Critic | Major | [Technical plan](../../funraid-server-description.md#technical-plan) recognized a race but left the mitigation and changed-hostname recovery implicit. The resolver can accept a stale hostname if the array stops and the hostname changes before Save reaches it. | Require the started array check before the final identity read. Identify changed hostname or model on readback and direct the user to review the server identity before retrying. A race remains if both the array state and hostname change after the checks, and a later read can only confirm the resulting identity. [Failed-save recovery](../../funraid-server-description.md#recover-from-a-failed-save) |
| Structural | Nit | Evidence was nested under Technical plan even though it documented compatibility and live test results for the whole feature. | Promote [Evidence](../../funraid-server-description.md#evidence) to a peer section. |
| Style | Nit | The non-atomic preflight caveat stood apart from any concrete implementation choice. | Retain the risk with the rationale for the array-state check and fresh identity read. [Alternatives considered](../../funraid-server-description.md#alternatives-considered) |

The roles required for the reads and mutation, the required hostname argument, and the tagged and live compatibility claims agree with the local discovery evidence. The scoped successful write and readback remain release checks.
