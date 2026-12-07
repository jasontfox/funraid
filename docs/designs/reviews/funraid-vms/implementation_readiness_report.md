# Virtual Machines implementation readiness review

- **Readiness and codebase, blocking.** Define the new shared holder’s observable contract, typed reader and state, generation and reset behavior, and compatibility with the existing detail-screen accessors before migrating them.
- **Readiness and style, major.** Make the build checkpoints and fixture assertions explicit for the state enum, malformed rows, service issues, and authorization. Verify that VM denial leaves authorized reads usable.
- **Codebase, major.** Add explicit Dashboard-state coverage for Docker’s stale and profile reset behavior, including icon cache reset. Existing feature-state suites cover the same loader behavior for other detail screens.
