# Shares implementation readiness review

- **Readiness, major.** Add ordered build checkpoints, explain tolerant decoding for malformed rows and values, and specify expected results for permission cases, duplicate order, and empty versus failed lists.
- **Readiness, nit.** Assign duplicate occurrences in response order before sorting.
- **Codebase, major.** Mark the operation for each allowed file and name the view hook that reloads on entry and profile change.
- **Style, nit.** Name the injectable fetch function and the information recorded in the README and roadmap.
