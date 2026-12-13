# Stage 9 Implementation Readiness

The review covered the design, implementation plan, prior Goldfish findings, the shared client and state entry points, and mock and disposable development verification. The plan is ready for preparation and implementation with individual write gates. Release scope depends on the evidence from those gates.

| Severity | Finding | Resolution |
| --- | --- | --- |
| Major | Release ownership omitted the user guide and roadmap. The Array update permission reaches beyond the six planned controls. | The release owner updates `README.md` and `docs/feature-iteration-plan.md` with the actual scope and release evidence. The user guide documents the broader grant and the WebGUI path for unsupported cases. |
| Major | The shared client caps total resource time at 15 seconds, so a 30-second request timeout alone cannot support Array writes. A logical observation can also contain multiple requests. | The plan specifies a separate Array session, parity mutation resource limits, shared monotonic observation deadlines, and active cancellation during partial responses. Verification covers delayed requests, partial bodies and canceled requests while preserving Dashboard and Docker limits. |
| Major | History dates and loosely correlated status cannot identify parity runs or distinguish cancellation from replacement or completion. | The plan defines a candidate joined contract using authoritative status, the start marker, canonical action and slots, phase and correction evidence, and a new endpoint marker for a same-run terminal outcome. It requires a same-second collision guard. Development verification can disprove a candidate mapping. Unverified cases remain unavailable. |
| Nit | The release roadmap path, confirmation dismissal and progress validity needed explicit wording. | The plan names the path, tests confirmation dismissal separately from Cancel Parity Check, and limits progress to valid position and size. |

Outstanding development evidence includes ordinary Start eligibility, exact parity marker semantics and correction-mode readback, supported version and key provisioning, and the trusted private app route. Mock results and static contract review are recorded independently of live evidence. The [implementation plan](../../funraid-array-management-implementation-plan.md) defines the required proofs and release decision.
