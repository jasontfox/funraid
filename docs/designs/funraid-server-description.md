# Funraid server identity

**Author** @jasontfox

**Status** Read-only for Funraid v0.17.0.

## Overview

Open **Server Settings → Identity** to see the server name, description, and model. An empty description displays **None**. A field that Unraid cannot report displays **Unavailable**. The section uses the existing Mocha labeled rows, which stack at accessibility text sizes.

## API and behavior

Use the saved HTTPS connection and key. Identity has its own named `vars { name comment sysModel }` query with `VARS:READ_ANY`, independent of License, Date & time, and API roles. Keep usable fields in a partial response and mark affected fields unavailable. Reuse the section’s permission and stale-reading recovery. [Shared architecture](../architecture.md)

## Evidence

The tagged Unraid 7.4.0 and 7.4.1 schemas and identity resolver and service files match. The authorized Unraid 7.4.1 server returned all three fields using the viewer key. Fixtures verify full and partial readings, missing values, empty strings, and independent permission denial. [Discovery](funraid-write-capabilities-discovery.md)

## Removed scope

The earlier design included editing the description. The Goldfish reports record that historical design. The shipped feature reads Identity only. [Historical reviews](reviews/funraid-server-description/)

### Live release check on Unraid 7.4.1

The two scoped description-save attempts coincided with Docker stop/start cycles at 6:26 PM and 6:30 PM EST on December 12, 2026. Both interrupted the verification runner. The API resolver sends the broader `changeNames=Apply` Identification request through `emcmd`, even when the hostname and model are preserved. The timing and shared handler make the description update the likely trigger. The exact internal restart condition still needs verification on an isolated Unraid host.

Read-only checks after the interruptions confirmed the original name, description, and model and a `STARTED` array. Docker reported five running and two exited containers. Both temporary API keys were revoked. The save, clear, and restore round trip was interrupted before it could be verified. Description editing was removed from the release because applying Identification settings can disrupt Docker. The read-only Identity section remains.

