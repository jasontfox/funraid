## What this proposes

The document proposes making existing in-content commands easier to recognize across Funraid using three visual treatments, while keeping navigation and other non-command controls native. It specifies command ordering and labels on Docker detail, recovery buttons in error content, responsive sizing and accessibility behavior, and checks for preserving existing operations and permissions.

## How the existing system works, per this document

Docker has a list-level update check and detail-level Update, Start, Stop, and Open Web UI actions, with availability reasons for some states. Existing commands use data and callbacks, and some already show activity sheets, result messages, or pending states. The document also describes cached refresh, WebGUI acknowledgment, recovery controls, and read-only views, but does not explain how those behaviors work.

### Findings on 0275a93

- Major C1, What people see. The acknowledgment and link are ambiguous. Explain the previous update check and distinguish the link destination.
- Nit C2, Trade-offs and checks. Name the simulator generations.

97a5280 explains the separate destinations and verification and specifies iOS 26 and 27.

### Recheck on 97a5280

- Major C3, What people see. Explain the existing unavailable states and how an uncertain update arises.
- Nit C4, What people see. Identify who verifies an update.

9923245 added the eligibility rules, an example of uncertainty and the person using Funraid as the actor.

### Recheck on 9923245

- Major C5, What people see. Define a current selection and the relationship between loading and eligibility.
- Nits C6 and C7, What people see and Trade-offs and checks. Separate displayed and primary names and specify the VM and observations.

8e0824e defines the selection, loading rules, names and VM procedure.
