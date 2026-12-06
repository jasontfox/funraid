# What this proposes

Funraid is an iPhone app for viewing one saved Unraid server’s name, version, array state, and parity activity. It uses read-only GraphQL requests over HTTPS, with the API key stored in Keychain. When a refresh fails, it keeps the last reading in memory with a stale label and timestamp. When the array is degraded, it shows reported disk details or available counts.

# How the existing system works, per this document

The iPhone sends requests to the Unraid server’s `/graphql` endpoint using a user-supplied API key, and routes traffic through an existing Tailscale connection or a trusted LAN HTTPS address. The document identifies candidate API fields for the dashboard, but says their behavior and the required key permissions still need verification against a real Unraid 7.4.0 server and its WebGUI.

## C1. Explain Tailscale setup

**Major.** Lines 19–20, 36–40, and 148. Explain what the administrator needs to set up on the phone and on Unraid. Describe where they get the full HTTPS URL and link the setup instructions.

## C2. Explain trusted LAN access

**Major.** Lines 20, 78, 148, and 152–155. Describe how the administrator gets a LAN HTTPS URL that iOS trusts. Explain the expected recovery from a certificate error and connect these steps to the direct LAN test.

The reviewer read the entire [design](../../funraid-phase-1.md) in a fresh context using the comprehension persona alone.
