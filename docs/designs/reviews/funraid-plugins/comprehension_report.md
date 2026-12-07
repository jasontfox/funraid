# Plugins comprehension review

## What this proposes

Add a read-only screen that lists the plugin filenames reported by an Unraid server, using the app’s existing authenticated connection. It strips `.plg` for display, sorts the names, handles partial or empty results, and preserves the previous inventory when a refresh fails. Permission and key errors guide the user to Connection Settings; replacing a server or key clears the prior reading and prevents an old response from appearing under the new profile.

The implementation plan adds a read model, query decoding, profile-scoped loading, a dashboard link, a Plugins view, tests, and project and documentation updates. Its checkpoints cover decoding and error cases, profile-change behavior, and simulator and release verification.

## How the existing system works, per this document

Docker lists installed containers, while users currently need the Unraid web interface to see OS plugins. Storage, Shares, Server Overview, and Docker already use a shared secure connection and saved key. The plan also points to Shares loading and profile invalidation patterns as the model for the new reader.

- **Nit.** Explain the relationship between a manifest file and the API’s filenames.
- **Nit.** Name the existing held-response test fixture and identify how to repeat the sanctioned live probe.
