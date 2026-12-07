# Boot Devices comprehension review

## What this proposes

List server-reported boot devices and their per-device status, filesystem and capacity. Render valid partial data and keep the last successful read after refresh failure.

## How the existing system works, per this document

One profile supplies the key and endpoint. Transport, capacity parsing and the profile-aware loading lifecycle already exist. The design now links the exact definitions and explains the generation token and synthetic fixture setup.

## Resolution

Cited the tagged API selection logic and explained which display and loading behavior comes from the existing infrastructure.
