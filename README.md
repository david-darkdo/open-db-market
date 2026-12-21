# Open Markets

Global marketplace and cross-border social commerce, built with Lovable Cloud and TanStack Start.

## Schema authority and compatibility
Versioned SQL in `drizzle/migrations` is the reproducible schema source. The Lovable migration tool applies changes, maintains the journal, and refreshes generated types. `drizzle/schema.ts` intentionally remains blank. Empty custom-migration snapshots are tool metadata, not an introspected inventory. Historical migrations must not be rewritten.

Legacy `dbm` migration names and `price_ngn` search results are retained for compatibility. New listing/service consumers use `amount` plus ISO `currency_code`; plans use `amount_monthly`. Triggers keep old monetary columns synchronized without conversion.

## Environment and reference data
The managed backend currently serves both preview and any future published app; separate staging/production isolation is not available in this configuration. Do not insert test identities or fixture inventory into this shared environment. Perform public/read-only checks here; run destructive and multi-actor fixture suites only against an explicitly isolated backend.

Six countries and seven currencies are populated; region/city references remain unpopulated. No comprehensive authoritative reference source, FX, carrier, payment, customs, email or push integration is configured. New geography structure and locale/timezone fields do not imply translated UI or guaranteed fulfilment.

## Implementation ownership and change control

All contributors and AI agents must follow [`docs/IMPLEMENTATION_OWNERSHIP_AND_CHANGE_CONTROL.md`](docs/IMPLEMENTATION_OWNERSHIP_AND_CHANGE_CONTROL.md) before changing this repository. The policy defines task ownership, concurrent-work protection, Git and migration discipline, security requirements, validation, and deployment handoff.

## Validation
Run `bunx vitest run` for unit/regression tests. Runtime role, concurrency, storage and replay certification requires an isolated test environment; unit tests do not certify RLS.
