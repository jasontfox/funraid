# Design critique

- **Major.** The draft treats the maintenance workflow as an open choice and offers a native Stop/Start exit. The user removed maintenance controls. Keep detection and require stable Normal for Stop and parity controls.
- **Major.** Good health on filtered GraphQL lists cannot prove the normal Start path. The tagged array builder omits entries without devices, while WebGUI start logic also checks missing pools, encryption, replacement, clear and unclean recovery cases. Require positive evidence and keep Start unavailable for configurations the supported API cannot establish.
- **Major.** A parity-only idle label suppresses non-parity jobs. Specify independent disk-work evidence and require agreement between raw resync indicators for known idle, running and paused. Withhold Stop for all pending, active, paused or indeterminate disk work.
- **Major.** The API has no operation ID or compare-and-swap. Discard confirmation on changed profile, server, action eligibility or run evidence. GraphQL history is not an acknowledgment. Require exact-run evidence for follow-up dispatch and verification. Completion or idle can occur independently of Cancel and should not be presented as cancellation.
- **Major.** Explain the trade-off when granting `ARRAY:UPDATE_ANY`. This authorizes adding and mounting disks as well as the in-app controls. Preserve viewer access and make write provisioning deliberate.
- **Nit.** Capture alternatives and failure trade-offs in the design. Keep fixture recipes and the polling schedule for the subsequent implementation plan.
