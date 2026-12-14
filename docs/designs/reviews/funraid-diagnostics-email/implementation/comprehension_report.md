**What this proposes**

Add a privacy-limited diagnostics report that groups accepted failures by operation and typed category, tracks recent occurrences, and formats a byte-limited report without raw error details. Capture failures across connection setup, feature reads, dashboard refreshes, and selected writes; clear history when the profile changes. Present one frozen report through a review sheet with copy and email handoff options, then integrate and verify the feature across simulators and an Unraid mock.

**How the existing system works, per this document**

The plan describes an app with a `FunraidState` generation token, profile setup and removal, `FeatureLoad` task and revision guards, and separate dashboard, Docker, notification, WebGUI theme, and array action flows. Those flows already manage visible errors, retries, read results, and write recovery. The proposed changes add diagnostic recording at their accepted failure points while retaining those existing owners and behaviors.

- **Major** in **Lane C**. “Mocha surface” needs the existing theme reference and color. Linked the shared UI guide and identified `Color.mochaSurface`.
- **Nit** in **Integration and verification**. The handoff did not identify the Mac alias or mock source. Named the verified alias and how to locate the existing mock in this workspace.
