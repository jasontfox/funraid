# Initial zoom-out review

- Major · User interaction. The reviewer questioned blocking Start and Stop for the whole registry check because those actions use runtime state. Resolve this with the concurrency contract for inventory reads and Docker actions.
- Nit · Goal. The detail pane needs one final behavior once the operator chooses whether the patch should offer a server-wide action there.
- No false compromise detected. The independent API scope review confirmed that the available API checks all images and that the per-container update mutation installs an image. The design uses the existing saved connection.
