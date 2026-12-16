## What this proposes

Add an on-demand check for newer Docker images that refreshes Unraid’s Docker digest cache for the whole inventory, then rereads inventory and shows the cached results in the existing Update status fields. The inventory screen gets a **Check for Updates** button; the detail pane shows the selected container’s result, and may also offer a server-wide check action. The design also specifies shared check state, user-facing outcomes, and acceptance coverage.

## How the existing system works, per this document

Funraid uses a saved HTTPS API key to read Docker inventory and its cached update status. Pull to refresh and the inventory refresh button perform lightweight cache reads; installing an available image is a separate **Update** action. Unraid exposes a server-wide digest refresh mutation requiring Docker write permission, which can contact registries and update shared caches, so a successful mutation acknowledgement does not guarantee a known result for every image.

## Findings

- Major · Goal and User interaction. The detail action needs a decision because only the server-wide check is available.
- Major · User interaction. A profile change cancels local work. Document that a dispatched server check may still run and which profile receives app status.
- Nit · Unraid contract. Name the API feature flag and explain how the app detects when the active schema omits the mutation.
