# System Log concepts brief

Let a person checking a failure on an iPhone read the most recent lines of the current Unraid system log. The WebGUI documents its log shortcut and Tools → Syslog. Leave diagnostic archives and previous logs for separate decisions.

The v4.37.11 API grants both `logFiles` and `logFile` through `LOGS:READ_ANY`. The service can request the last N lines in file order. It scans the file to count and read its lines, so cap the eligible size and refresh only when requested. An inventory read may return an empty list on filesystem errors.

Unraid 7.4.1 returned the system log at 902,432 bytes in a 34-file inventory. It let both saved keys read a 25-line page in file order (1,700 bytes at the probe). A separate 1-line query matched the last line byte for byte and reported the same total. No raw lines were saved. The metadata also showed one USB flash boot device with `DISK_OK` through `array.bootDevices`; evaluate a separate boot status slice and keep the slot status distinct from a health check. The tagged schema has plugin installation operation tracking plus existing parity state, but no general job inventory or Mover status query.

[WebGUI tour](https://docs.unraid.net/unraid-os/getting-started/explore-the-user-interface/tour-the-web-gui/) · [Diagnostics and logs](https://docs.unraid.net/unraid-os/troubleshooting/diagnostics/capture-diagnostics-and-logs/) · [Tagged log resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/logs/logs.resolver.ts) · [Tagged log service](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/logs/logs.service.ts)
