# Shares consolidated EGM review

All five stages completed with independent reviewers. The first and intermediate zoom-out stages found no remaining design-level issues.

| Report | Action |
| --- | --- |
| [Initial zoom out](zoom_out_report.md) | Confirmed the release boundary and reuse of the existing connection and UI. |
| [Comprehension](comprehension_report.md) | Defined the profile generation, snapshot, and permission steps in the design. |
| [Design critique](critic_report.md) | Expanded the alternatives for mixed inventory, ambiguous capacity, and the query selection. Separated permissions and recovery from layout and refresh. |
| [Intermediate zoom out](intermediate_zoom_out_report.md) | Confirmed the review changes preserved the read-only scope. |
| [Implementation readiness](implementation_readiness_report.md) | Added file actions, build checkpoints, tolerant row decoding, the view lifecycle hook, and specific acceptance assertions. |

The design records the fixture-only cases for disk-share shape and Shares permission denial. They are acceptance checks for the build.

## Recheck after the live comparison

The initial implementation showed that the API’s used value could match array-wide usage across many rows. The release now shows available space using the free value the WebGUI also reads. An independent review found no major issues with the narrower release. It confirmed that the native state uses KiB and the tagged API parser converts it to decimal KB, so Funraid multiplies the API value by 1,000 to format bytes.
