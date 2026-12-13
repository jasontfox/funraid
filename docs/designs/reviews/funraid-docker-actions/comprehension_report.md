# Comprehension Review

## What this proposes

Add container details and Start, Stop, Update, and Web UI actions to the existing Docker inventory. Gate actions on fresh read data, confirm destructive actions, and use exact IDs with a preflight read to prevent acting on a different container. Verify outcomes through a new inventory read, preserve uncertain results for user recovery, and avoid automatic retries.

## How the existing system works, per this document

The app already reads Docker inventory through `FunraidDockerContainers`, uses a shared transport and response mapper, and has icon handling, read limits, and inventory UI. Unraid exposes named GraphQL mutations: Start and Stop reread by the same ID; Update runs the Docker Manager script and can return a matching container under a replacement ID. The document says update progress cannot be reliably correlated through WebGUI messages, so the app should verify an update using image IDs in its own readback.

## Findings

- **Major.** Define managed eligibility as `isOrphaned == false` and say how missing values affect Update.
- **Nit.** Clarify the reported count as zero currently eligible rows with an available update.
