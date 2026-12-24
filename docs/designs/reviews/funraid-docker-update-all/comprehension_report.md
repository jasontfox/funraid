## What this proposes

Add an Update All action to the Docker list. A person reviews the eligible containers and exclusions, confirms once, then the app rechecks each reviewed target and updates containers serially, verifying every success against fresh inventory. Failures and interruptions stop or skip work under stated rules; no queue is persisted or resumed.

## How the existing system works, per this document

The current list has a server-wide Check for Updates action that refreshes cached image status, while pull to refresh only reads inventory. Updating one container already has an operation, Docker read/update grants, and WebGUI verification requirements for uncertain outcomes. The proposal reuses that operation and saved connection, but the document does not explain its exact request/acknowledgment contract.

## Findings

C1–C3 (major) required concrete exclusion rules, replacement verification and the current update and recovery contract. C4 (nit) requested named test environments. The revised design specifies all four.
