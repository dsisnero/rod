# Documented Divergences

> **Status: current reference** (2026-11-23). This page is the documentation
> reference for every `intentional_divergence` row and for the upstream-skipped
> tests that remain listed as `ported` in the Porting ledger
> (`plans/inventory/go_baseline.json`). Row-level notes carry the specific
> symbol or behavior rationale.

## Unexported Go helpers

Tree-sitter discovery reports unexported Go helpers alongside the public API.
The Crystal port does not expose them as public API; their behavior is inlined
into the public Crystal methods they support. These rows are recorded as
`intentional_divergence` with the note "unexported Go helper; no public Crystal
API surface (tree-sitter discovery)". They are omitted from `worklist`/`plan`
because they are non-work rows.

## Go-only repository tooling

Upstream repository tooling is not ported as a public Crystal surface:

- `lib/docker/*` — release/docker helper scripts; the Crystal port has its own
  release process and no Docker release script (Phase 4).
- `lib/proto/generate/*`, `lib/assets/generate/*`, `lib/devices/generate/*`,
  `lib/js/generate/*`, `lib/launcher/revision/*` and similar generators — the
  Crystal port uses its own generator under `src/pdlgen/` (`make generate`).
- `lib/examples/*` and `lib/utils/*` repo-local developer utilities — examples
  and tooling exist in the Crystal tree on their own paths where applicable.

These rows are recorded as `intentional_divergence` with notes pointing at the
Crystal replacement or stating that the Go-only helper needs no port.

## Structural and behavioral divergences

The accepted Crystal idioms and the small set of behavioral differences from
go-rod are documented in [Baseline and Tooling](baseline-and-tooling.md)
(including the target-cache, event-stream, launcher, keyboard, `StreamReader`,
`Network.setUserAgentOverride` and `Page.cleanupStates` notes). Each such row
in the ledger names its Crystal equivalent in the row notes.

## Upstream-skipped tests

Four upstream Go tests are skipped with `t.Skip` and therefore have no active
Crystal execution target: `browser_test.go::test::TestOldBrowser`,
`input_test.go::test::TestNativeDrag`,
`lib/cdp/client_test.go::test::TestMassBrowserClose` and
`setup_test.go::test::TestLintIgnore`. They remain listed in the ledger with
notes recording the upstream skip; this page is their documentation reference.
