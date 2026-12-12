# Stage 9 · Implementation Readiness

Three independent Goldfish reviewers completed this stage. They checked the detailed plan against the implementation-readiness standard, the shared architecture, and the existing notification design. The codebase reviewer also inspected the client, response model, refresh holder, app state, screen, and test fixtures.

| ID | Priority | Finding | Resolution |
| --- | --- | --- | --- |
| IR1 | Major | The plan did not specify how a partial readback replaces the reading. | A readback with one usable page replaces the snapshot. The missing page has no rows, count, or actions. Test both combinations. [Technical plan](../../funraid-notification-actions.md#technical-plan) |
| IR2 | Major | The verification list omitted HTTP 401, GraphQL `UNAUTHENTICATED`, and mixed-error precedence. | Treat rejected keys as distinct from permission denial and cover both in the client tests. Show the matching recovery message. [Request, decode, and display](../../funraid-notification-actions.md#detailed-implementation-plan) |
| IR3 | Major | The writer seam and action transitions needed concrete definitions. | Specify the typed writer closure, its acknowledgment contract, and the transitions that control readback, stale state, action errors, and profile changes. [Action transitions](../../funraid-notification-actions.md#action-transitions) |
| IR4 | Major | The plan lacked an exact list of files and the intended action for each. | List the exact files for implementation, tests, documentation, review, and release versioning. [File scope](../../funraid-notification-actions.md#file-scope) |
| IR5 | Nit | The plan did not name build and test gates for each phase. | Add checks after read and request integration, state coordination, and full screen integration. |
| IR6 | Nit | The replacement refresh did not specify cancellation or task ownership. | Start a new revision immediately, cancel the older task, and ignore its completion. Treat interruption of current readback as a read error. |
| IR7 | Nit | “Live-client defaults” left the writer's default unclear. | State that the writer defaults to the existing client. |
| IR8 | Nit | The text-size requirement did not describe the expected layout. | Require row wrapping at larger Dynamic Type sizes. |
| IR9 | Nit | The mutation test wording was ambiguous. | Specify one named mutation per action and the unchanged ID in the request variables. |

All findings were applied and the affected sections rechecked. Ready for implementation.
