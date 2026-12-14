# Comprehension review

## What this proposes

Add a screen for independently confirmed array Start and Stop and parity Start, Pause, Resume, and Cancel when fresh evidence supports the requested action. New checks are non-correcting. The user removed Maintenance Mode controls after the draft.

## How the existing system works, per this document

Unraid exposes six GraphQL actions across array and parity. Its WebGUI can start in maintenance with a separate parameter the GraphQL API lacks. Array status combines the md and filesystem states, and parity history or resolver errors can lag after a command.

## Findings

- **Major.** Specify the live fields and known values that authorize each action, including usable parity and a sufficiently safe normal Start. Unknown cases must stay unavailable.
- **Major.** Define Normal, Maintenance, Stopped, transition, conflict, and stale conditions from md, filesystem and mode state.
- **Major.** Explain what is permitted and what can be claimed when parity operation identity has no usable marker.
- **Major.** Define the confirmation snapshot and what changes invalidate it. Each follow-up action needs its own fresh state and confirmation.
- **Nit.** Specify the bounded readback schedule in the implementation plan.
