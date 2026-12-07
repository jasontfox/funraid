# Server Settings concepts brief

Give the operator a read-only summary of the saved connection’s API roles, the server’s local registration details, and its Date & Time settings. Keep one API key. These fields answer different questions and require independent operations.

| Read | Tagged contract | Live Unraid 7.4.1 |
| --- | --- | --- |
| `me { roles }` | `ME:READ_ANY`. The resolver returns the request actor and its roles. This is the saved key’s API identity, separate from the WebGUI’s local users or Unraid.net account. | Development key returned Viewer. Limited key received HTTP 200 with FORBIDDEN on `me`. |
| `registration { type state expiration updateExpiration }` | `REGISTRATION:READ_ANY`. The values come from local emhttp state. Dates are millisecond strings and the resolver uses zero when an expiry does not apply or no applicable value is known. This is license metadata. | Both keys returned Basic plan and Basic state, expiration zero and update expiration null. |
| `systemTime { timeZone useNtp }` | `VARS:READ_ANY`. Configured zone and NTP/PTP enablement. The resolver can fall back to UTC with no zone and false with no enable flag. | Both keys returned a zone and an enabled flag. |
| `settings` and OS updates | `settings { __typename }` succeeds for both keys. Its unified values are a broad JSON document. The schema has no typed OS-update check. Docker and Tailscale status fields describe their own update sources. | No broad settings values, account data, credentials, URLs, license files or update mutations requested. |

Defer WebGUI local user inventory, broad setting reads, release-channel eligibility checks and direct update checks until a suitable supported read can be verified. Check for updates in the WebGUI.

[WebGUI settings](https://docs.unraid.net/unraid-os/getting-started/set-up-unraid/customize-unraid-settings/#date--time) · [Updating Unraid](https://docs.unraid.net/unraid-os/updating-unraid/) · [Tagged me resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/user/user.resolver.ts) · [Registration resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/registration/registration.resolver.ts) · [System time resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/system-time/system-time.resolver.ts) · [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql)
