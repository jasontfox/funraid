# Power comprehension review

## What this proposes

A read-only view of a named UPS, its reported status, battery charge, and runtime. The UI qualifies fallback defaults and distinguishes valid empty, partial and failed reads.

## How the existing system works, per this document

The app has one saved HTTPS profile and uses the existing connection settings form to verify a replacement key. The shared loader coalesces reads, retains a stale snapshot for a failed refresh and resets when the active profile changes.

## Resolution

Defined profile reset, named the existing grants and recovery steps, cited the versioned fallback contract, and clarified which failures invalidate individual fields or the whole read. Added the stale timestamp label and the order of compound status flags.
