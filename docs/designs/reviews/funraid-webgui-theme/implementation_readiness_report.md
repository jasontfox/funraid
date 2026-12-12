# Implementation Readiness

Three independent Stage 9 reviewers supplied findings. The resolutions below are applied to the design. Implementation, simulator, build, and live verification are pending.

| Reviewer | Severity | Finding and resolution |
| --- | --- | --- |
| Readiness | Major | The state plan left post-write transitions implicit. Step 3 requires fresh readback after acknowledged and uncertain writes. A match clears the draft. A different known, unknown, or failed read keeps the draft and requires a successful manual refresh before a fresh Save. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Readiness | Major | The mutation acceptance rule was incomplete. Step 2 requires an exact lowercase acknowledgment and fixtures for absent, invalid, and mismatched results. Step 3 routes definite denial and rejected keys to local recovery without readback. [Technical plan](../../funraid-webgui-theme.md#technical-plan) · [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Codebase | Major | Intermediate checkpoints lacked verification. Steps 1–4 now pair the independent read, mutation API, state, and UI with focused verification before the final Release build. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Codebase | Major | The existing request payload supported only a notification ID and the response helper lacked variables. Step 2 passes optional `any Encodable` through the shared transport, keeps the notification JSON, and omits query-only variables. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) · [Shared transport](../../../../Funraid/UnraidClient.swift) |
| Style | Major | Step 2 names the two request variable types and identifies rejected-key mapping and **Connection Settings** recovery. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Style | Major | Step 3 advances the generation and cancels the task on profile change. A preflight conflict updates the confirmed display while retaining the selection. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Style | Nit | Step 1 adds a read-only row, and step 4 adds write controls. [Detailed plan](../../funraid-webgui-theme.md#detailed-implementation-plan) |
| Style | Major | The live continuity check requires unchanged array and container runtime states and no Docker service restart in syslog during an otherwise quiet window. The signed iPhone install is an independent follow-up verified as v0.18.0 build 20 without launch. [Verification and release](../../funraid-webgui-theme.md#verification-and-release) |
