# Comprehension Review

## What this proposes

Add notification triage to the existing iPhone screen: show the first 20 Unread and Archive entries with server counts, let users archive or restore one entry at a time, and refresh both sections after each move. Keep the current reads available with a viewer key, explain how to replace a key when a write is denied, and preserve usable readings when a refresh fails. The detailed plan assigns the work across request decoding, write coordination, list interactions, regression checks, simulator verification, and release evidence.

## How the existing system works, per this document

The existing Notifications screen reads notifications when opened or refreshed and uses the saved connection. It already has a Notifications design that describes bounded reads, permission recovery through Connection Settings, stale readings, list decoding, and profile changes. The new plan extends that read flow with Archive data and mutations, while keeping existing reads usable for keys that lack write access.

## Findings

- **Nit.** Goals and scope and Verification evidence and constraints use “viewer key” without saying whether this refers to a role or a set of grants. The design now describes the existing read-only key and names the added write grant.
- **Nit.** Technical plan leaves the root error path, partial-field handling, and `PrefixedID` implicit. The design now specifies the path, gives a field fallback example, and describes the API-issued ID.
- **Nit.** Recover from a failed action and Technical plan leave the retry eligibility implicit. The design now requires a successful fresh read of the source page containing the selected ID, and distinguishes that from a failed read that retained old data.
