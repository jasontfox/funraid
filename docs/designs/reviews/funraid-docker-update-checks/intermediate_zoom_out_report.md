# Design recheck

The revised design has no open major findings for the inventory slice. The check and Docker actions serialize through profile-scoped state. Ordinary reads can join the post-check readback, and a previous read cannot overwrite it. The inventory action can ship independently and the selected detail reflects the resulting shared reading. A detail trigger requires a decision about invoking the server-wide check there.
