# Docker critic review

Round 1 covered the feature design, lines 1–131, using the shared architecture guide and linked repository context. The design, structural, and style reviewers completed their assigned reads. [Docker design](../../funraid-docker.md) · [Proposed repairs](goldfish_review_report.md)

| ID | Severity | Scope | Finding |
| --- | --- | --- | --- |
| `egm-design-1-1` | Major | Lines 103–105 and 111 | The design promises Connection Settings from Docker. The current dashboard owns its own sheet state, and the feature section does not say how the Docker screen opens the existing form. |
| `egm-design-1-2` | Major | Lines 22 and 71–72 | The minimum version is 7.4.0. The author confirmed compatibility, and the documented live results cover 7.4.1. Readers need to distinguish the evidence behind the minimum from the version on which the full query and permission-denied response were recorded. |
| `egm-design-1-3` | Major | Line 88 | The feature section names the rejected optional fields but leaves the retry condition and HTTP handling implicit. The current dashboard parser returns a generic error for non-200 responses. |
| `egm-structural-1-1` | Major | Lines 128–131 | The non-functional requirements cover diagnostics and refresh. Failure isolation, icon transport, and request limits appear elsewhere, which makes the design's safeguards harder to review together. |
| `egm-style-1-1` | Nit | Line 22 | Define the basis and scope of the 7.4.0 compatibility statement. |
| `egm-style-1-2` | Nit | Lines 118, 122, and 126 | The alternatives repeat approval language. State the decisions and trade-offs directly. |
| `egm-style-1-3` | Nit | Line 126 | Describe the concrete benefit of a fixed query. It uses one request on servers that expose both fields. |

## Round 2

Three fresh reviewers completed the feature design review for lines 1–135. The five findings are recorded below. Two are major, so this round does not count toward the two clean rounds required to finish the critic stage. [Round 2 proposed repairs](goldfish_review_report.md#round-2-proposed-repairs)

| ID | Severity | Scope | Finding |
| --- | --- | --- | --- |
| `egm-design-2-1` | Major | Lines 102–103 | The stale-reading rule appears under other failures only. A Docker permission denial can happen after an earlier successful load and needs the same stale-reading behavior. |
| `egm-structural-2-1` | Major | Lines 130–134 | The request limits are now explicit. Explain how memory and image loading behave as the container count grows. |
| `egm-structural-2-2` | Nit | Lines 102–107 | The Docker screen gives a Connection Settings action for missing permissions. Specify its recovery action for a rejected or expired key. |
| `egm-style-2-1` | Nit | Line 54 | “Refresh in the foreground” leaves it unclear whether bringing the app to the foreground itself triggers a load. |
| `egm-style-2-2` | Nit | Line 103 | “Show the relevant error” leaves the message source and default wording unspecified. |

## Round 3

Three fresh reviewers completed the review of feature lines 1–139. The stale-reading and inventory-size issues from round 2 did not recur. One new major finding remains open. [Round 3 proposed repairs](goldfish_review_report.md#round-3-proposed-repairs)

| ID | Severity | Scope | Finding |
| --- | --- | --- | --- |
| `egm-design-3-1` | Major | Lines 22 and 71 | The documented live probe is on 7.4.1. The reviewer requested separate evidence for the author-confirmed 7.4.0 minimum or a change to the minimum. |
| `egm-design-3-2` | Major | Lines 100 and 135–136 | A server-supplied icon URL can point to another host. Define which destinations the app accepts, how it handles redirects, and how much image data it downloads. |
| `egm-structural-3-1` | Nit | Lines 52 and 54 | The feature section describes text and colors but leaves its Dynamic Type and VoiceOver expectations in the implementation plan. |
| `egm-style-3-1` | Nit | Line 15 | “Quick container check” is subjective. State which container information becomes available in Funraid. |
| `egm-style-3-2` | Nit | Lines 136–137 | The adjacent request-load and inventory-size bullets repeat when icons are fetched. |

## Round 4

Design, structure, and style reviewers completed their review of feature lines 1–145 on retry after the first attempts reached a usage limit. The structural review returned no findings. The remaining major finding concerns the memory and concurrency limits for icon loading. [Round 4 proposed repairs](goldfish_review_report.md#round-4-proposed-repairs)

| ID | Severity | Scope | Finding |
| --- | --- | --- | --- |
| `egm-design-4-1` | Major | Lines 142–144 | A 2 MiB compressed file can decode to a large image. The cache count limit does not express a byte budget, and several visible rows can start downloads together. Define decoded image size, cache cost, and concurrent download limits. |
| `egm-style-4-1` | Nit | Lines 11 and 15 | The last sentence of **The Problem** repeats the container information already described in **Overview**. |

## Round 5

All three reviewers completed their assigned reads and audited feature lines 1–145. Structure and style returned no findings. The design reviewer raised two major findings. This round reached the five-round cap with two open findings and without two consecutive clean rounds. [Round 5 proposed repairs](goldfish_review_report.md#round-5-proposed-repairs)

| ID | Severity | Scope | Finding |
| --- | --- | --- | --- |
| `egm-design-5-1` | Major | Line 142 | An icon URL can point to any trusted HTTPS origin, including a reachable private service other than the saved server. Specify which destinations the app may contact and use the placeholder when a destination is rejected. |
| `egm-design-5-2` | Major | Lines 88 and 114 | The Docker compatibility retry needs the HTTP 400 response body. The existing Storage parser classifies that response as unexpected before decoding GraphQL. Define the boundary between shared transport and operation-specific response handling. |
