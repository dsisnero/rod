# Resuming Work

This is the first thing to read in a new session. It takes a few minutes to get
back to a known-good state.

## 0. Resolve the porting CLI

```bash
export SKILL_DIR="$HOME/.config/opencode/skills/porting-parity"
export PORTING_BIN="$(sh "$SKILL_DIR/scripts/resolve.sh")"
"$PORTING_BIN" capabilities
```

`native_discovery`, `typed_extraction`, `sqlite`, `typed_reconcile` and
`process_verification` must be `true`. If the resolver cannot reach GitHub, a
verified cached release binary is fine; the resolver still validates its
checksums against the release manifest. The `Makefile` targets resolve the same
binary when `PORTING_BIN` is unset.

## 1. Read where we are

- `plans/parity.md` — start at the **Where we are** block. It names the current
  focus, the ordered "Next up" list, last commit and gate results, and links the
  detail pages under `plans/parity/`. Do not re-derive state from git history;
  check its size (`wc -l -c plans/parity.md`) before reading, then follow only
  the page needed for the task (`plans/parity/audit-playbook.md` for
  recipes/gotchas, `baseline-and-tooling.md`, or the relevant
  `plans/parity/phases/*.md` archive).
- The live ledger is the SQLite store at `plans/project/` (gitignored);
  `plans/inventory/go_baseline.json` is the committed seed and reviewable
  export, and `porting.json` holds the roots and planning scope (mirrored in
  `plans/inventory/go_scope.json`). Read the ledger through the CLI, never by
  editing the export:

  ```bash
  "$PORTING_BIN" inventory --config porting.json
  "$PORTING_BIN" worklist --config porting.json --limit 20
  ```

- `plans/parity/divergences.md` documents the accepted `intentional_divergence`
  rows and upstream-skipped tests.

Fresh clone only (the store is ignored in Git): `plans/porting_init.json` seeds
the store from `plans/inventory/go_baseline.json`:

```bash
"$PORTING_BIN" initialize --config porting.json --request plans/porting_init.json
```

## 2. Confirm the working tree

```bash
git log --oneline -10
git status
```

The last commit should be the previous feature (`port: ...`), committed
atomically. If the tree is dirty, finish or stash before starting.

## 3. Confirm a clean baseline

```bash
make format
make lint
make test
make porting-inventory
make porting-audit
make porting-reconcile
```

`make lint` and `make test` must pass before changing anything (`make test`
takes several minutes and borrows one pooled Chrome). `make porting-audit` must
exit 0; compare `make porting-reconcile` status and diagnostics with the
**Where we are** block. Recorded drift or pre-existing failures are the next
work to address rather than something to ignore.

After any ledger change, export the manifest for review:

```bash
make porting-export
```

## 4. Pick the next feature

Take the first unchecked item in the **Next up** list (or the next prioritized
unit from `worklist`/`plan`). For each feature:

1. Read the upstream source under `vendor/rod` and the nearest upstream tests.
2. Port the tests first (red → green); never weaken assertions.
3. Record references/status with the CLI (`update` for `missing`,
   `in_progress`, or `partial`; `complete` only with verification evidence when
   completion is configured), then export the manifest.
4. Satisfy the **Definition of done** in `AGENTS.md` (API, tests, gates,
   ledger + export, `plans/parity.md` status + **Where we are** refresh,
   divergences).
5. Commit atomically with the `port: ...` message format from `AGENTS.md`.

## If the plan is split

Keep `plans/parity.md` within **200 lines / 16,000 UTF-8 bytes**. It is the live
entrypoint: handoff, next feature, gate counts and links only. Detailed
checklists, references and history live in linked pages under `plans/parity/`
(active references plus archived snapshots; each page is marked complete /
in-progress / archived, and the entrypoint names the file/feature being worked
on next). Read only the linked page needed for the current feature; never append
long completed-feature narratives back into the entrypoint, and never truncate
history to meet the budget — move it to a linked page and rebase relative
links/anchors. Check the budget with `wc -l -c plans/parity.md`.

## Environment notes

- Upstream is pinned at `vendor/rod` commit `d38c753` (2026-08-11, latest
  upstream `main`; newest upstream tag `v0.116.2` is older).
  `plans/inventory/go_port_inventory.tsv` is the frozen pre-adoption TSV
  ledger retained as provenance; the adoption report and identity map are
  `plans/inventory/go_import_report.json` and
  `plans/inventory/go_import_map.json` (strict migration complete: 5901/5901
  legacy rows transferred, 4 resolved by the reviewed map; inputs hashed in the
  report). The current ledger is the Porting store, not the TSV.
- Parity runs through the installed `porting-parity` skill and the versioned
  `porting` CLI described in `AGENTS.md` > Parity tooling. `scripts/` holds only
  repo-specific helpers (`check_generate_crystal.sh`, `stress_live_specs.sh`);
  never copy parity logic into the repository.
- Live specs borrow one pooled Chrome (`spec/support/live_browser_pool.cr`), so
  `make test` launches a handful of browsers instead of one per example and
  removes their profiles on exit. `ROD_POOL_STATS=1 make test` prints the launch
  count; `ROD_CHROME_BIN` overrides the Chrome path. No spec may hide behind
  `ROD_REAL_BROWSER` (`spec/live_spec_gating_parity_spec.cr` enforces that).
- The checkout is on exFAT, which surfaces AppleDouble `._*` sidecars. The
  `Makefile` strips them from `src`, `spec`, `examples` and `bin` before
  `format`, `lint` and `test`; `.gitignore` ignores `._*`. If a git pack
  operation prints `non-monotonic index .../._pack-*.idx`, delete the sidecars
  with `find .git -name '._*' -delete`.
- Crystal caches belong in `.crystal-cache/` (git-ignored):

  ```bash
  CRYSTAL_CACHE_DIR=$PWD/.crystal-cache crystal run \
    examples/compare-chromedp/download_file/main.cr -- \
    -rod "bin=/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
  ```

- Use `./temp` for scratch files; `make clean` empties it.
