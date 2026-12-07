# Plugins design critique

- **Design, major.** The resolver applies permissions to the field and enumerates the filenames together. Do not model entry-level permission outcomes. Explicitly identify minimum-version schema support for the exact query.
- **Style, major.** Distinguish one load at a time from one load per profile, and clarify the handling of invalid strings.
- **Style, nit.** Specify alphabetization by displayed stem, name missing entries in the warning, and link to the reused error messages.
- **Structure.** No actionable findings.
