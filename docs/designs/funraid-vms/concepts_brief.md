# Funraid Virtual Machines concepts brief

**Author** @jasontfox

List guest names and power states from the saved server. The release covers read-only visibility. Start, stop, reboot, console access, and configuration are separate capabilities. [Unraid VM Manager](https://docs.unraid.net/unraid-os/manual/vm-management/)

The exact names, IDs, and states operation on Unraid 7.4.1 returned one named guest with `SHUTOFF` using the development key. The limited key returned HTTP 200 and `FORBIDDEN` at `vms`. The tagged minimum schema exposes `vms.domains` with nullable groups and a VM ID, state and optional name. Both resolver fields require `VMS:READ_ANY`. The VM service lists active and inactive guests. If libvirt, the server’s VM manager, is unavailable, the domains resolver can return a GraphQL error instead of a list. Live tests did not start a guest or change VM Manager settings. [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql) · [VM resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/vms/vms.resolver.ts) · [VM service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/vms/vms.service.ts)
