# Funraid Parity History concepts brief

**Author** @jasontfox

Show the most recent history recorded by Unraid, separately from the running parity status. Unraid’s History records parity checks and read checks. The API returns dates, result codes, duration in seconds, and the reported error count. It provides no field to distinguish these operation types. [Unraid check history](https://docs.unraid.net/unraid-os/using-unraid-to/manage-storage/array/array-health-and-maintenance/#check-history)

The live operation returned 252 dated records with each test key on Unraid 7.4.1. There were 245 completed and seven cancelled records, and 247 had zero reported errors. All dates included a timezone and were parseable, but the response was not strictly ordered by date. One duration was negative. The tagged API reads and reverses the whole file. It requires Array read access and has no limit or paging argument. A missing file causes a load error and invalid individual measurements can surface as field errors. [Tagged schema](https://github.com/unraid/api/blob/v4.37.11/api/generated-schema.graphql) · [Resolver](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/array/parity.resolver.ts) · [History reader](https://github.com/unraid/api/blob/v4.37.11/api/src/unraid-api/graph/resolvers/array/parity.service.ts)

Ship an on-demand list of at most 20 dated records, sorted newest first. Show result, elapsed duration, and reported errors when available. Keep the full history off the Storage and dashboard refresh paths.
