# Comprehension Review

**What this proposes**

Add a WebGUI section to Server Settings that reads and changes the saved Unraid server’s theme through the existing HTTPS connection and API key. The owner chooses Azure, Black, Gray, or White and explicitly saves; Funraid’s own appearance stays Catppuccin Mocha. The interface keeps the last confirmed theme visible while a selection is pending, handles refreshes and uncertain write outcomes without retrying automatically, and explains missing permissions or how to recover a key.

**How the existing system works, per this document**

The app already has separate requests for Identity, License, Date & time, and API roles. The plan adds an independent `display { theme }` read and uses `customization.setTheme` to write the choice; Unraid saves it in `dynamix.cfg` and reloads its in-memory Dynamix configuration. The resolver and service inspected for the plan do not call the Identification handler or service restart commands, though a concurrent edit can occur between the preflight read and mutation. The document says read-only probes against an authorized Unraid 7.4.1 server found the same theme for viewer and admin keys; a live mutation and reload remain release checks.

## Findings

- **Major.** Define a current reading and which response takes precedence across out-of-order reads.
- **Major.** Define connection generation and the disposition of old responses.
- **Nit.** Name the GraphQL operations.
- **Nit.** Specify when restoration must leave a concurrent change in place.
