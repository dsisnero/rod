# Go → Crystal Parity Plan

**Source of truth**: `vendor/rod` (go-rod) at `d38c753`
**Target**: Crystal port under `src/`, specs under `spec/`
**Language**: `go` · **Ledger**: Porting SQLite store `plans/project/` (export `plans/inventory/go_baseline.json`)
**Last evaluated**: 2026-12-23

## Where we are

**Current focus:** nothing in flight. The tree is clean and pushed, every gate is
green. The last *feature* commit is Phase 69 (`Browser#page` accepts go's
`Target.createTarget` options, so `newWindow`/`background`/`forTab` and the
browser context are forwarded instead of being hard-coded to nil). The six
commits after it are repo hygiene, not phases (examples compile gate and
incremental `make examples`, plain example output, example rebuild triggers,
bang-alias call sites, legacy discovery script/id migration). Full handoff text:
[Where we are snapshot (2026-11-23)](parity/where-we-are-snapshot-2026-11-23.md).

The element-context audit (56/62/63), the `gson.Int` sweep (64), the trace-site
sweep (65), the `Element.Wait*` timing sweep (66), the swallowed element errors
(67), the stream-reader error flow (68), the page-creation options (69) and the
examples/docs/builder pass are closed.

**Last commit:** the last *feature* commit is Phase 69 (`port: forward page
creation options like go`), followed by the six hygiene commits listed above;
`git log --oneline -7` shows the current head. No work is in flight.

**Gates (2026-12-23, after the Porting ledger migration):** `make format` pass ·
`make lint` pass (241 files) · `make check-examples` pass (30 example files) ·
`make test` pass (761 examples, 0 failures) · porting gates pass: `inventory`
(store revision `f2be118b12f933eb048ad1aaf17d0b61` number 0, 7083 rows),
`audit --include-tests` ok (7083 rows / 7083 discovered / 0 errors),
`reconcile --typed --include-tests` status `analyzed` (0 diagnostics) · upstream
Go suite: 8/9 packages pass, `go-rod/rod` main package has browser-timing
failures (see Next up).

**Porting ledger:** legacy TSV decisions (5901 rows) were strictly imported into
the Porting SQLite workflow on 2026-12-23: 5897 matched automatically, 4
`Pool[T]` generic method identities resolved by the reviewed map
`plans/inventory/go_import_map.json`, then 248 rows received documentation
references (`plans/parity/divergences.md`) so `audit` is clean. Provenance:
`plans/inventory/go_import_report.json`, frozen legacy ledger
`plans/inventory/go_port_inventory.tsv`, intermediate seed
`plans/inventory/go_baseline.merged.json`. Detail:
[baseline and tooling](parity/baseline-and-tooling.md).

**Coverage:** every exported Go API is `ported` (export: 5603 `ported` /
54 `skipped` legacy protocol rows / 244 `intentional_divergence` / 1182
`missing` — the latter are test-file helper declarations newly discovered by the
Porting CLI around the 297 `ported` test rows; the four upstream `t.Skip` tests
are documented in [divergences](parity/divergences.md)). Phases 23–69 all came
from *auditing `vendor/rod` area by area*, so new work has to be found by
comparing behaviour. The ranked recipes and the swept-so-far list live in the
[audit playbook](parity/audit-playbook.md).

**Next up:**

1. **[code, red-green] Next parity phase — the audit queue is empty; use the
   [audit playbook](parity/audit-playbook.md).** It keeps the recipes that found
   Phases 23–69 (class sweep, ported-test audit, untested-method audit, payload
   round-trip), the list of areas already swept, the loop checklist, gotchas and
   porting traps. The next phase comes from a behaviour diff, not from a missing
   symbol.
2. **[code, small] `must_page` ignores the variadic URL join.** go's
   `Browser.MustPage(url ...string)` joins the parts with `/`
   (`must.go:69-73`), so `MustPage("http://host", "path")` targets
   `http://host/path`; the port takes a single `String`. A variadic overload
   (`must_page(*url : String)`) keeps the current calls working and matches the
   upstream signature.
3. **[code, small] Default browser logger format.** go's `DefaultLogger` is
   `log.New(os.Stdout, "[rod] ", log.LstdFlags)` (`utils.go:67`), so a traced run
   prints `2026/11/23 04:34:41 [rod] wait load <Page …>`; the port's
   `Util::Defaults.logger` is Crystal's `::Log.for("rod")`, which renders
   `2026-11-23T04:34:41Z   INFO - rod: [wait] visible <…>` (timestamp, severity,
   source, bracketed span). The information is the same, the shape is not;
   aligning means a small `Log::Backend` that writes `"<date> <time> [rod] " +
   message` to stdout, with a spec pinning a rendered line. Do it together with a
   decision on the bracketed `[wait]` label (`Rod.trace_type_label`) versus go's
   bare `wait`.
4. **[verify] Upstream Go suite flakiness:** `github.com/go-rod/rod` failed
   `TestPageElements` and `Example_basic` on 2026-11-17 while the other eight
   packages passed. Re-run before reading anything into a failure — these are
   browser-timing issues in the vendored project, not port gaps. Run with
   `GODEBUG=tracebackancestors=1000`.
5. **[verify] Generation no-op gate:** `make check-generate-crystal` regenerates
   the pinned vintage (`CDP_CHROMIUM=160.0.8168.1`, `CDP_V8=16.0.61`) into
   `temp/cdp_generated/` and diffs it against `src/cdp`; it passes with a warm
   cache and needs network on a cold one (PDL files come from googlesource.com).
   Re-run it after any template edit — Phase 30 and 59 both hand-edited generated
   output alongside its template.
6. **[optional cleanup]** The repo tracks built binaries (`rod`, `bin/pdlgen*`,
   `pdlgen*`), so local builds keep showing up as modified files. Decide whether
   to untrack them.
7. **[optional follow-up]** `spec/cdp_client_parity_spec.cr` and
   `spec/launcher_parity_spec.cr` still launch their own browsers. That is
   deliberate — they exercise the CDP client and the launcher itself
   (`TestLaunchClient`, `Browser.close` handling) — so only revisit it if a
   future spec needs a pooled page on top of its own client.
8. **[optional tooling]** Typed `reconcile` currently maps 661/7083 source rows
   by owner identity (1472 ambiguous, 4950 unmapped due to Crystal naming and
   inlined helpers, plus 205 skipped/failed Go test-provider reports). Add
   reviewed `renames`/`consolidate` rules in `plans/parity_rules.yml` only when a
   specific chunk needs typed mapping; do not weaken `audit`.

## Plan pages

- [Audit playbook](parity/audit-playbook.md) — **active reference**: audit
  recipes, swept-so-far list, loop checklist, gotchas, porting traps.
- [Baseline and tooling](parity/baseline-and-tooling.md) — **current reference**:
  baseline counts, Porting ledger adoption, accepted structural divergences,
  guardrails.
- [Documented divergences](parity/divergences.md) — **current reference**:
  rationale and documentation reference for `intentional_divergence` and
  upstream-skipped test rows.
- [Phases 1–20](parity/phases/phase-01-20.md) — archived snapshot (completed).
- [Phases 21–40](parity/phases/phase-21-40.md) — archived snapshot (completed).
- [Phases 41–58](parity/phases/phase-41-58.md) — archived snapshot (completed).
- [Phases 59–69](parity/phases/phase-59-69.md) — archived snapshot (completed).
- [Where we are snapshot (2026-11-23)](parity/where-we-are-snapshot-2026-11-23.md)
  — archived snapshot of the previous handoff block.

## Keeping this plan resumable

- This file is the live entrypoint: keep it within **200 lines / 16,000 UTF-8
  bytes** (`wc -l -c plans/parity.md`). It holds only the handoff, next feature,
  gate counts and links.
- Detailed checklists, references and history live in the linked pages under
  `plans/parity/`. Read only the page needed for the current task; mark split
  pages complete/in-progress or archived, and rebase links when moving content.
- Per-symbol state lives in the Porting SQLite store (`plans/project/`,
  gitignored) and the reviewable export `plans/inventory/go_baseline.json`; work
  items are feature-sized (roughly one branch/commit). Change the ledger only
  through the CLI (`porting update`/`complete`/`export`).
- Session continuity, the definition of done and the commit-message convention
  live in [AGENTS.md](../AGENTS.md); the full resume checklist is
  [docs/resuming.md](../docs/resuming.md).
