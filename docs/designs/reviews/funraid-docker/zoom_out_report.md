# Docker initial zoom-out review

Two independent Goldfish reviewers read the full Docker design and its linked repository context, including the shared architecture guide and the current client and dashboard code. The feature specification spans lines 1–127. The implementation plan begins at line 128. [Docker design](../../funraid-docker.md) · [Shared architecture guide](../../../architecture.md)

## Architectural simplicity and reuse

**Nit. Keep delivery details in the implementation plan.** The design includes branch naming, file-by-file changes, stub transport tests, named simulator runtimes, and paired-iPhone verification. Those details belong below the implementation plan boundary, where they already appear. Keep the query contract, permission behavior, and profile invalidation visible in the architectural sections.

The reviewer found reusable connection, refresh, stale-reading, GraphQL error-path, navigation, and color patterns in the current app. The dedicated read-only screen and independent Docker request fit those patterns. The proposed Docker model and view cover feature-specific behavior.

## Architectural trade-offs

No false compromise detected.

The shared profile and transport keep connection setup in one place. The separate Docker request keeps Storage accessible with its existing permissions. The bounded optional-field retry gives up one request on affected servers to preserve the core container inventory.
