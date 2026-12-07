# Virtual Machines design critique

- **Design, major.** A single failed lookup inside the server can fail the whole domain list. Limit partial-row behavior to results that actually include usable rows.
- **Design, major.** The resolver maps libvirt’s blocked state to API `IDLE`. Use wording that describes a guest waiting for a resource.
- **Design, nit.** Name the tagged minimum-schema evidence. The selected fields exist there and on the live host.
- **Structure.** No actionable findings.
- **Style, nit.** Clarify row identity, refresh instructions, reused messages, and the distinction between view layout and profile-based state.
