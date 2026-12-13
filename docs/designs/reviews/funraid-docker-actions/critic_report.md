# Critic Review

- **Design, major.** Use one exact Update eligibility predicate in the UI and preflight. Require `isOrphaned == false`, an available update, Running or Stopped, a nonempty primary name, and an image ID. Missing orphan information disables Update.
- **Design, major.** The server reports cached update information. A new inventory read does not query current registry digests. Describe this limit and compare with the separate `refreshDockerDigests` mutation.
- **Structure, major.** Compare the primary feature design alternatives and state the trade-off behind each decision.
- **Structure, nit.** Add a short problem and release scope.
- **Style, nit.** Combine the rules for unavailable optional fields. Separate outcome handling from retry requirements.
