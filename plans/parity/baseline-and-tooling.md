# Baseline and Tooling

> **Status: current reference** (last updated 2026-12-23). Baseline counts,
> Porting ledger adoption provenance, accepted structural divergences and
> guardrails. The live handoff is [plans/parity.md](../../plans/parity.md).

## Baseline

| Metric | Value |
|---|---|
| Porting ledger rows | 7083 rows: 5603 `ported` + 54 `skipped` + 244 `intentional_divergence` + 1182 `missing` (test-file helper declarations newly discovered by the Porting CLI; the legacy ledger tracked 5901 rows) |
| Porting CLI | `v0.1.6` verified via the installed `porting-parity` resolver; capabilities: `native_discovery`, `typed_extraction`, `sqlite`, `typed_reconcile`, `process_backend`, `process_verification` all true; protocol v1 |
| Porting store | `plans/project/` (gitignored), project `f2be118b12f933eb048ad1aaf17d0b61`, revision 12 |
| Export / seed | `plans/inventory/go_baseline.json` (7083 rows); planning scope inline in `porting.json`, mirrored in `plans/inventory/go_scope.json` |
| Audit (`--include-tests`) | PASS: 7083 rows, 7083 discovered, 0 missing, 0 stale, 0 errors, 0 warnings |
| Typed reconcile (`--include-tests`, `--target-include src`) | status `analyzed`, 7083 mappings, 3392 surfaces, 0 diagnostics; mapping coverage: 661 matched, 1472 ambiguous, 4950 unmapped_source; one warning (205 test-provider reports failed/skipped) |
| Crystal specs | 113 files, 773 examples, 0 failures (2026-12-23, Chromium `158.0.8127.37`) |

The port is at **functional parity** for all exported Go APIs and all Go tests.

## Porting ledger adoption (2026-12-23)

The legacy curated TSV (`plans/inventory/go_port_inventory.tsv`, 5901 rows) was
adopted through the canonical `porting-parity` import-repair workflow:

- Fresh full-scope baseline (tests included): `plans/inventory/go_baseline.json`
  at the time of import, 7083 rows, SHA-256
  `8509a907470a07ca38579df64f908d7d17c19604460a6b60500b62ae0416fa47`.
- Legacy ledger SHA-256:
  `9be1e29366052e61316ff80d26b8c0a2db70bd74cb3d4d38470010a4c57656ed`.
- First strict `import --require-complete` transferred 5897/5901 rows. Four
  legacy generic method identities (`must.go::method::Pool[T].MustGet`,
  `utils.go::method::Pool[T].Cleanup/Get/Put`) were resolved to
  `Pool.*` by the reviewed identity map
  `plans/inventory/go_import_map.json`; the full original input then completed
  strictly with `migration_complete: true`, 0 conflicts, 0 unmatched.
- Reviewed intermediate seed: `plans/inventory/go_baseline.merged.json`;
  persistent import report: `plans/inventory/go_import_report.json` (input
  hashes, row mapping evidence, provenance).
- Temporary store audit exposed 244 `intentional_divergence` rows missing a
  documentation reference and four upstream-skipped `ported` tests with no
  references. They were repaired through `porting update` in a temporary store
  by adding `plans/parity/divergences.md` as a documentation reference (not by
  downgrading statuses), then exported and compared with the seed (same 7083
  IDs, statuses and notes; 248 rows gained the documentation reference).
- Live store seeded from the exported manifest (`plans/porting_init.json`),
  then `inventory`, `audit --include-tests`, and
  `reconcile --typed --include-tests --target-include src` were run; the
  adopted store passed and `porting.json` records the reconciliation paths.
- Rules (`plans/parity_rules.yml`): `match_owner: true`, `match_inherited: true`.
  The legacy TSV and old parity snapshots/scripts are retired; the frozen TSV is
  retained only as provenance and is not a gate input.

The earlier Forge tree-sitter vocabulary migration notes are preserved as an
archived snapshot in
[archived legacy tooling notes](archived-legacy-tooling.md).

## Structural divergences (accepted idioms, no action)

- Go `Browser.cachePage/loadCachedPage` store `*Page` in the same `sync.Map` as
  CDP state; Crystal uses a dedicated `@targets : Hash(String, TargetInfo)`
  with the page on `TargetInfo` (`browser.cr:225-250`).
- Go `Page.initEvents` creates a per-page event bus that calls `sessionCancel`
  on detach; Crystal exposes `Page#event` (`page.cr:537`) which ends the stream
  on detach/destroy and filters by session.
- Go `Launcher.getBin/getURL/hasLaunched/setupCmd/osSetupCmd` are inlined into
  Crystal `Launcher#launch` / `kill` (`launcher.cr:855-1000`, `@is_launched`
  at `launcher.cr:549`).
- Go `KeyActions.balance` → Crystal `balanced_actions` (`keyboard.cr:126`);
  `Keyboard.getModifiers` → `modifiers_unlocked` (`keyboard.cr:164`).
- Go `lib/docker` and `lib/proto/generate` are repo-local tooling; the Crystal
  port has its own generator (`src/pdlgen/`) and no Docker release script.
  Recorded as `intentional_divergence` in the Porting ledger (Phase 4), not
  ported.
- Go `StreamReader` exposes a public `Offset *int` field that `Read` forwards but
  never advances, and `Read` **discards** a chunk whose `IO.read` response also
  reports `eof`. The port takes the offset in the constructor and advances it per
  chunk, and keeps an `eof` chunk's data (serving the buffered tail before
  honouring `eof`), because dropping it can truncate a stream. Chrome never
  answers `eof` with data today (`IO.read` without a size returns the whole
  payload with `eof: false`, then an empty `eof: true`), so the difference is
  defensive. `MustPDF` differs too: go never closes the reader, the port closes
  it and ignores a close failure (`must.cr`). Recorded in the ledger (Phase 68).
- go-rod sends `Network.setUserAgentOverride` from `Page.SetUserAgent` /
  `devices.Device.UserAgentEmulation` (`page.go:150-157`), but Chromium's
  protocol marks that command `redirect Emulation`
  (`third_party/blink/public/devtools_protocol/domains/Network.pdl` at
  `160.0.8168.1`, line 1225) and `src/pdlgen` drops redirected commands
  (`src/pdlgen/cli.cr:322-325`), so no `Cdp::Network::SetUserAgentOverride`
  binding exists. The port calls `Cdp::Emulation::SetUserAgentOverride` — the
  command the alias redirects to, with identical parameters (verified live on
  Chrome 158: both set `navigator.userAgent`). Do not "fix" this back to the
  Network domain; it would have to be hand-written outside `src/cdp`.
- The individual rationales for all `intentional_divergence` rows and the four
  upstream-skipped tests are collected in
  [divergences.md](divergences.md).

## Guardrails

- The Porting SQLite store `plans/project/` is the live ledger (ignored in Git);
  `plans/inventory/go_baseline.json` is the committed seed and reviewable
  export. Change the store through the CLI and run `make porting-export`; never
  hand-edit the export to change status.
- Do not weaken Go tests or fixtures to make Crystal green.
- Do not add ledger rows for Go-only tooling as `ported`; use `porting update`
  with `intentional_divergence` (notes + documentation reference) or `skipped`
  (notes).
- Ledger statuses accepted by `porting audit`: `missing`, `in_progress`,
  `partial`, `ported`, `skipped`, `intentional_divergence`. `ported` comes from
  `porting complete` (or is preserved from the reviewed import); `skipped` and
  `intentional_divergence` require notes, and `intentional_divergence` also
  requires a documentation reference. `audit` validates every reference path.
- `make porting-reconcile` is advisory typed mapping; `make porting-audit` is
  the hard shape/drift gate. Never weaken either gate or edit baseline/export
  by hand instead of reviewing a migration.
- Commit each completed phase as one atomic `port:` change.
