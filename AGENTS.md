# Rod Crystal

<!-- crystal-forge: parity-workflow=porting-parity source=dsisnero/porting -->

> **How to resume:** read `plans/parity.md` first and use its **Where we are**
> block (current focus + ordered "Next up"), then run `make lint` and
> `make test`. Details: [docs/resuming.md](docs/resuming.md). Do not re-derive
> state from git history.

Crystal port of [go-rod/rod](https://github.com/go-rod/rod) (Go), a high-level
browser automation library, vendored at `vendor/rod` (commit `d38c753`,
2026-08-11, latest upstream `main`; upstream's newest tag `v0.116.2` is older).
The upstream Go code is the source of truth: all logic must match Go, differing
only in Crystal idioms and libraries.

## Commands

```bash
make install   # shards install
make update    # shards update
make format    # crystal tool format --check src spec examples bin
make lint      # ameba --fix, then ameba
make test      # crystal spec
make check-examples  # compile every example (they are not part of `make test`)
make examples        # build example binaries into temp/examples, incrementally
make clean     # rm -rf ./temp/*
```

Porting parity gates (SQLite store `plans/project/`, seed/export
`plans/inventory/go_baseline.json`):

```bash
make porting-inventory
make porting-audit
make porting-reconcile
```

Specs that drive a real browser borrow one pooled Chrome
(`spec/support/live_browser_pool.cr`, go-rod's `testerPool`), so `make test`
launches a handful of browsers rather than one per example. Use
`ROD_POOL_STATS=1 make test` to see the launch count, `ROD_CHROME_BIN` to point at
a different Chrome, and `RodSpec.with_isolated_browser` for examples that change
browser-wide state or kill the browser. No spec may hide behind an env flag
(`spec/live_spec_gating_parity_spec.cr`). Details:
[docs/testing.md](docs/testing.md).

CDP bindings are generated, not hand-written: `make generate` (Crystal
`pdlgen`). See [docs/generation.md](docs/generation.md).

## Docs

- [Resuming work](docs/resuming.md)
- [Architecture](docs/architecture.md)
- [Development](docs/development.md)
- [Coding Guidelines](docs/coding-guidelines.md)
- [Testing](docs/testing.md)
- [CDP generation](docs/generation.md)
- [PR Workflow](docs/pr-workflow.md)
- [Changelog](CHANGELOG.md)

> Parity status, next work and known gotchas live in
> [plans/parity.md](plans/parity.md).

## Principles

1. Upstream behavior is the source of truth; `vendor/rod` wins over local
   preference.
2. Port behavior, not style. Use Crystal idioms only after behavioral
   equivalence is verified.
3. Port upstream tests early and never weaken assertions to make Crystal green.
4. Track parity in `plans/parity.md` and `plans/inventory/`.
5. Commit one completed feature at a time.

## Work tracking

There is no external issue tracker. `plans/parity.md` is the work queue:
its **Where we are** block holds the current focus and the ordered "Next up"
list. Per-symbol state lives in the SQLite store `plans/project/` (gitignored)
and its reviewable export `plans/inventory/go_baseline.json`; the legacy
`plans/inventory/go_port_inventory.tsv` is retained only as pre-adoption
provenance.

- Add follow-up work to **Next up** as you discover it, instead of silently
  widening scope.
- Do not create ledger rows for Go-only tooling as `ported`; use `update` with
  `intentional_divergence` (notes + documentation reference) or `skipped`
  (notes).
- Change the ledger through the CLI, not by editing the exported manifest; run
  `make porting-export` after a workflow batch.

### Parity tooling

Parity runs through the [`porting-parity` skill](https://github.com/dsisnero/porting/tree/main/skills/porting-parity)
and the versioned `porting` CLI. `porting.json` names the roots (`vendor/rod` to
`.`), the SQLite store (`plans/project/`, gitignored), and the curated planning
scope (inline; mirrored in `plans/inventory/go_scope.json`). The JSON manifest
at `plans/inventory/go_baseline.json` is the seed and reviewable export;
`plans/parity_rules.yml` holds normalization rules, and generated reconcile
snapshots live under `plans/generated/parity/go/`.

Resolve the CLI from the installed skill (or set `PORTING_BIN` to a verified
binary whose `capabilities` report `native_discovery`, `typed_extraction`,
`sqlite`, `typed_reconcile` and `process_verification` as true):

```bash
export SKILL_DIR="$HOME/.config/opencode/skills/porting-parity"
export PORTING_BIN="$(sh "$SKILL_DIR/scripts/resolve.sh")"
"$PORTING_BIN" capabilities
```

Parity gates (run from the repository root; the Makefile resolves the same
CLI and accepts `PORTING_BIN`):

```bash
"$PORTING_BIN" inventory --config porting.json
"$PORTING_BIN" audit --config porting.json --language go --include-tests
"$PORTING_BIN" reconcile --typed --config porting.json --source-language go --include-tests --target-include src
```

After a workflow batch, export the ledger for review:

```bash
"$PORTING_BIN" export --config porting.json --out plans/inventory/go_baseline.json
```

Fresh clone only (the store is ignored in Git): `plans/porting_init.json` seeds
the store from `plans/inventory/go_baseline.json`:

```bash
"$PORTING_BIN" initialize --config porting.json --request plans/porting_init.json
```

Record the CLI capability list, audit result, reconcile status, and store
revision in the **Where we are** block. Never copy parity logic into this
repository, and never run an older TSV workflow alongside it; the legacy TSVs
and copied scripts were retired after the reviewed migration. If the skill is
absent, install it for the active agent and scope:

```bash
gh skill install dsisnero/porting porting-parity --agent codex --scope user
```

## Session continuity (read this first)

`plans/parity.md` is the single source of truth for where we are. At the start
of every session:

1. Read `plans/parity.md` and use its **Where we are** block to find the current
   focus and the ordered "Next up" list. Only load the linked detail page(s)
   needed for the task (`plans/parity/audit-playbook.md`, baseline notes, or the
   relevant archived phase page) — do not load all history to resume.
2. Skim `git log --oneline -10` and `git status` to confirm the working tree.
3. Confirm `PORTING_BIN` resolves through the installed `porting-parity`
   skill, then run `make lint`, `make test`, and the porting gates
   (`make porting-inventory`, `make porting-audit`, `make porting-reconcile`)
   before changes.

See [docs/resuming.md](docs/resuming.md) for the full resume checklist.

### Keeping `plans/parity.md` resumable

- `plans/parity.md` starts with a **Where we are** block (`Current focus`,
  `Next up`, last commit, gate results). Keep it accurate after every feature.
- Work items are feature-sized (roughly one branch/commit). Per-symbol state
  lives in the SQLite store (`plans/project/`, ignored) and the reviewable
  export `plans/inventory/go_baseline.json`, not in the plan.
- The baseline manifest is a **current-state** artifact for the pinned upstream
  revision (`vendor/rod` `d38c753`); re-base it with the skill's reviewed
  `refresh`/`migrate` workflow instead of appending across versions.
- Keep the live entrypoint within **200 lines / 16,000 UTF-8 bytes** — check with
  `wc -l -c plans/parity.md`. It holds only the handoff, next feature, gate
  counts and links.
- Detailed checklists, references and completed-phase history live in linked
  pages under `plans/parity/` (active references such as
  `audit-playbook.md` / `baseline-and-tooling.md`, and archived snapshots under
  `plans/parity/phases/`). Mark each page's status, name the file/feature being
  worked on next, label historical counts as archived snapshots, and rebase
  relative links when moving content. Never truncate history to meet the budget;
  read only the page needed for the current task.

### Definition of done for every feature (required)

A feature is complete only when all of the following are true, and all of it
must be committed as **one** atomic commit before starting the next feature:

1. the API surface is implemented and behavior matches `vendor/rod`;
2. upstream tests (or equivalent characterization specs) exist and pass;
3. gates pass: `make format`, `make lint`, `make test`, and the porting gates
   (`make porting-inventory`, `make porting-audit`, `make porting-reconcile`);
4. relevant ledger rows are updated through the porting CLI (or kept as
   reviewed by `update`/`complete`), `make porting-export` refreshes
   `plans/inventory/go_baseline.json`, and the porting gates pass;
5. `plans/parity.md` status is updated and the **Where we are** block refreshed
   (current focus + next up);
6. any intentional divergence is documented (in `plans/parity.md` and/or the
   commit message).

### Commit message

Start with `port:` and a one-line feature name, then bullets for what changed
(files, divergences, spec coverage), then the gate results and the upstream
revision (`go-rod/rod d38c753`). Keep one feature per commit so a new session
can resume from the commit alone.

## File system guidelines

- Use `./temp` for temporary files created during testing or development; it is
  git-ignored and `make clean` empties it.
- Never commit temporary files, generated binaries, or `.crystal-cache/`.

## Landing the plane (session completion)

When ending a work session, complete ALL steps below. Work is NOT complete until
`git push` succeeds.

1. **Record remaining work** — leave the follow-ups in `plans/parity.md`'s
   **Next up** list so nothing depends on memory.
2. **Run quality gates** (if code changed) — `make format`, `make lint`,
   `make test`, plus `make porting-inventory`, `make porting-audit`, and
   `make porting-reconcile`.
3. **Update the plan** — tick finished items in `plans/parity.md` and refresh
   the **Where we are** block.
4. **Push to remote** — mandatory:

   ```bash
   git pull --rebase
   git push
   git status  # MUST show "up to date with origin"
   ```

5. **Clean up** — clear stashes, prune remote branches, empty `./temp`.
6. **Verify** — all changes committed AND pushed.
7. **Hand off** — leave `plans/parity.md`'s **Where we are** block current so
   the next session can resume from it.

Never stop before pushing, and never leave the hand-off as "ready to push" —
push it.
