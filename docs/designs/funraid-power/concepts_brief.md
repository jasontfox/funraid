# Power concepts brief

Show the server's reported UPS status, battery charge and estimated runtime in Funraid. Use the saved key and address. The first release answers whether Unraid reports a UPS and what it reads about the battery.

On Unraid 7.4.1 (API 4.37.12), both saved keys returned one named APC device with exact status `ONLINE`, charge 100% and estimated runtime 2,934 seconds. Both configured-service reads returned null. No settings changed. WebGUI documentation identifies these readings under UPS Settings. There was no live no-device or denied response to compare.

The tagged UPS resolver in v4.37.11, which is unchanged in v4.37.12, calls `apcaccess`. Empty command output returns a GraphQL error. A partially filled response may emit the default row `ups1` / `My UPS`, status `Online`, charge 100%, or runtime 3,600 seconds. The UI must preserve that ambiguity. The captured live runtime differs from the fallback. Use fixtures for missing data, placeholder device, lost communication and denied access. Leave NUT-only hardware verification and management controls for later.

[UPS Settings](https://docs.unraid.net/unraid-os/getting-started/set-up-unraid/customize-unraid-settings/#ups-settings) · [Tagged resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/ups/ups.resolver.ts) · [Tagged UPS service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/ups/ups.service.ts)
