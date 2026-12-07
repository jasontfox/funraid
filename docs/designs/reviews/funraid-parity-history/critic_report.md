# Parity History design critique

- **Data semantics, major.** The server can substitute zero for an absent source count or blank duration. Document this limitation and make clear that Funraid displays API-reported measurements.
- **Empty state, nit.** Define an empty list with GraphQL errors as a load failure.
- **Style, major.** Separate empty/partial states and authorization rules into distinct decisions. Clarify warning cues, key guidance, and fixture groups.
- **Structure.** No actionable findings.
