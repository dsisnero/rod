# Archived Legacy Tooling Notes (2026-11-23)

> **Status: archived snapshot.** Historical notes from the pre-Porting
> tree-sitter vocabulary migration. They are preserved as evidence only; the
> live workflow is the Porting SQLite ledger described in
> [baseline and tooling](baseline-and-tooling.md).

The curated ledger is keyed on Chiasmus' native labels. The regex vocabulary it
used before 2026-11-23 is retired:

| retired regex label | tree-sitter label | example id change |
|---|---|---|
| `func` | `function` | `browser.go::func::New` → `browser.go::function::New` |
| `struct` | `class` | `browser.go::struct::Browser` → `browser.go::class::Browser` |
| `type` (interfaces) | `interface` | `lib/cdp/client.go::type::WebSocketable` → `...::interface::WebSocketable` |
| `const` / `type` / `method` / `test` | unchanged | — |

The vocabulary mismatch is resolved: the ledger was re-based on 2026-11-23 (see
below). `PORT_PARSER=tree-sitter` is now authoritative, and the checker requires
the manifest to match discovery exactly — including unexported helpers.

---

## Tree-sitter vocabulary migration (2026-11-23)

`scripts/` now forwards to the installed skill and `make` pins
`PORT_PARSER=tree-sitter`, so the curated ledger and both snapshots use the
native labels. Identity is (file, name), so `status`/`crystal_refs`/`notes`
carried over: 1393 `struct`→`class`, 68 `func`→`function`, 10
`type`→`interface`; 5667 rows matched, and 9 regex artifacts were dropped
(constants inside Go template strings in `lib/assets/generate/main.go` and
`lib/launcher/revision/main.go`, plus the `{{.name}}` pseudo-methods that
`lib/proto/generate/main.go` only emits as text).

The 233 unexported helpers that tree-sitter newly discovers are recorded as
`intentional_divergence` (they have no public Crystal API surface), and the one
previously-missed exported symbol — `utils.go::function::NewPool` — is `ported`
to `Rod::Pool(T)` (`src/rod/types.cr`, `spec/pool_spec.cr`). The earlier
"63 missing / 3422 stale" numbers came from comparing native ids against the
regex manifests and are obsolete.
