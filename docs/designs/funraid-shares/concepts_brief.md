# Funraid Shares concepts brief

**Author** @jasontfox

Open Shares to find a share by name and see the available storage space Unraid reports for that share. The dashboard keeps its existing storage status and links to the separate inventory. Use the saved connection and a read-only query.

## Evidence

| Check | Result |
| --- | --- |
| Scope | The tagged resolver requires `SHARE:READ_ANY`. Both saved test keys could read Shares on Unraid 7.4.1. Use fixtures for a Shares-specific denial. |
| Inventory | Both keys returned HTTP 200 with no GraphQL errors. The exact app query returned 13 named rows, matching the independently queried `vars.shareCount` on the test server. Exportable disk-share rows were absent from the live response. |
| Readings | Each row returned positive JSON integers for `used` and `free`. All 13 returned zero for `size`. The user-share parser rounds from KiB to decimal KB and uses zero for an unparseable reading. |
| Disk shares | The resolver appends exportable disk shares to user shares. Its disk branch supplies a name and free space from the disk state, omits used space, and does not supply an ID. The selection can omit the non-null GraphQL ID and keep rows from both branches. The schema exposes no share-kind field. |

The WebGUI user-share list uses the same share-state file as the API for free space. Its optional web size calculation is separate from the API used figure. The implementation check found that 11 of 13 API used readings matched the array-wide used amount within 100 KB and 11 free readings matched array-wide free space. This supports treating free space as an available-storage reading that may be shared across rows. The app leaves out used space because its per-share meaning could not be verified. Confirm the displayed app values against the live API and treat the tagged sources as evidence for units and the branches without live examples. [Shares resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/shares/shares.resolver.ts) · [Share selection](https://github.com/unraid/api/blob/v4.37.11/api/src/core/utils/shares/get-shares.ts) · [Share processing](https://github.com/unraid/api/blob/v4.37.11/api/src/core/utils/shares/process-share.ts) · [User-share parser](https://github.com/unraid/api/blob/v4.37.11/api/src/store/state-parsers/shares.ts) · [WebGUI ShareList](https://github.com/unraid/webgui/blob/master/emhttp/plugins/dynamix/include/ShareList.php)

## Release boundary

Ship an alphabetical inventory with the reported free-space reading. Treat zero as ambiguous and leave per-share usage, totals, share types, export settings, file browsing, and changes to shares for later work. Keep usable values and rows when another field is missing. [Iteration plan](../../feature-iteration-plan.md)
