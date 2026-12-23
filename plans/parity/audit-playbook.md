# Audit Playbook

> **Status: active reference** (last updated 2026-11-23). Used by **Next up**
> item 1 in [plans/parity.md](../../plans/parity.md). No work is in flight.

This page holds the audit recipes, swept-so-far list, loop checklist, gotchas
and porting traps that used to live in the plan entrypoint.

## Next up item 1 — audit recipes

1. **[code, red-green] Next parity phase — the audit queue is empty; use these
   recipes.** Every exported symbol is `ported` (inventory: 5603 `ported` / 54
   `skipped` / 244 `intentional_divergence` — of which 233 are unexported
   helpers discovery now reports; tests: 297 `ported`, the only four `N/A`
   rows are upstream `t.Skip`s), so the next phase comes from a behaviour
   diff, not from a missing symbol. Each recipe below produced at least one
   Phase; they are ranked by hit rate:
   - **Class sweep.** Pick one Go construct and grep both trees for it:
     `defer <restore>()`, `select {`, `Unwrap()`, `<domain>.enable`,
     `Context(el.ctx)`, `gson.Int(0)`, `json:\",omitempty\"`,
     `evalHelper(js.X)`, `EnableDomain(`, `.Call(el)`, `gson.(Int|Str|Bool)(`,
     `tryTrace(`, `rescue` (where go returns the error). Phases 23/24 (closed
     channels), 27/28 (`Unwrap`/`errors.Is`), 54/55 (`bool` + `omitempty`), 56
     (`Context(el.ctx)`), 57/58 (`EnableDomain`), 59 (helper vs hand-written JS),
     62 (`Contextable`, i.e. `.Call(el)` vs `.call(@page)`), 64 (`gson.Int`
     forces a field present), 65 (trace sites) and 67 (a `rescue` that swallowed
     an error go propagates) all came from it.
   - **Ported-test audit.** For every `vendor/rod/*_test.go` function, check the
     Crystal spec drives the same path. Stub-only ports hide real bugs: Phase 43
     (`TestHandleAuth` -> `Fetch domain is not enabled`), Phase 47
     (`Element#parents` always answered `[]`).
   - **Untested-method audit.** `def`s in `src/rod/**` that no spec names are
     cheap leads (98 of 453 at Phase 55; most are `must_*` wrappers, the rest are
     accessors and helpers).
   - **Payload round-trip.** Record a CDP request with a stub client and compare
     its bytes with what Go's `gson`/`encoding/json` would emit; that is how the
     `fromSurface`/`callFunctionOn` bugs were found, and Phase 60 (`CaptureDOMSnapshot`
     silently dropping go's four `include*` flags, plus its discarded
     `DOMSnapshot.enable` call).
   - **Swept so far, do not re-audit:** context/cancellation (23, 26), event hub
     (24), launcher/manager (21, 25, 29, 34), error types (27, 28), quad geometry
     (30, 49), `Element.Wait*` (31), lookup probes (32), `wait_interactable` (33),
     `ElementsByJS` (35), hijack (36), `WaitDownload` (37), input mac mode (38),
     `Pages#find` (39), `LoadResponse` (40), `SelectAllText` (41), `HandleAuth`
     (42, 43), `LoadState` + screenshot viewport (44), element queries +
     `parents` (45, 47), iframe panic handler (46), generation gate (50),
     `Search` + root-repaint rule (51), dev-helper overlays (52), `Expose` (53),
     capture flags (54), `browser.go` `Page`/`Pages`/cookies/devices table (55),
     element context (56), `EachEvent`/`WaitEvent` (57), `SetExtraHeaders` /
     `HandleDialog` (58), `Element#input` + `set_document_content` +
     `cleanupStates` + `reload`/`close` (59), `CaptureDOMSnapshot` + every
     `*: true` proto flag in `vendor/rod/*.go` (60), every `evalHelper(js.X)`
     call site / all 33 `lib/js` helpers (39, 59, 61), element CDP requests /
     `Element.Call` + `Contextable` + the iframe-element refresh (56, 62, 63),
     every `gson.(Int|Str|Bool)` payload site (64), every `tryTrace`/`tryTraceQuery`/
     `tryTraceReq` site (65), the `Element.Wait*` ticker/`select` timing (66),
     `interactable`'s swallowed covered-check error (67), `StreamReader`'s
     swallowed close error / truncated `eof` chunk (68), `Browser#page`'s
     hard-coded `Target.createTarget` options (69), `must_page` variadic URL join
     (70), default logger format + trace label decision (71), input trace span
     ordering + Go slice/`%.2f` formatting (72). `Key.Encode` payloads match
     (Phase 38).

## Loop checklist

What "done" means for every phase (AGENTS.md is the authority):

1. red-green: the new spec fails for the intended reason before the fix (stash
   the src change and watch it fail, or write the spec first);
2. `make format`, `make lint`, `make test` (~3m, 773 examples),
   `make check-examples` (every example compiles), and the Porting gates
   `make porting-inventory` / `make porting-audit` / `make porting-reconcile`;
3. `plans/parity.md`: new Phase entry + **Where we are** + **Next up** updated;
4. `CHANGELOG.md` `Unreleased` entry (`Added`/`Changed`/`Fixed`);
5. ledger rows the change touched (`porting update` for status/references/notes,
   or a documented `intentional_divergence` row), then `make porting-export`;
6. one `port: ...` commit (what changed, divergences, gate results, upstream
   `d38c753`) and `git push` — never leave a finished phase for the next loop.

**Gotchas:** parity runs through the installed `porting-parity` skill and
versioned `porting` CLI (see AGENTS.md > Parity tooling). A discovery-vs-ledger
mismatch is a real gate failure: fix the ledger through the CLI (`porting
update`, or a reviewed `refresh`/`migrate` on a vendor bump) and re-export with
`make porting-export`; never edit the exported manifest by hand to hide it.
`make generate-crystal` is not reproducible by default (`--latest`); pin
`CDP_CHROMIUM`/`CDP_V8` (Phase 8 records the working pair).
Chrome dropped the `console`, `database` and `schema` domains, so those
inventory rows are `skipped` and `spec/cdp_legacy_proto_parity_spec.cr` is gone.
The upstream Go suite panics in its leak detector unless
`GODEBUG=tracebackancestors=1000` is exported. The checkout is on exFAT, so a
generation emits `._*` AppleDouble sidecars — strip them before counting files.
`Launcher#kill` cannot reap Chrome's children: go-rod starts the browser with
`Setpgid: true` so `killGroup(-pid)` reaches them, while Crystal's `Process` has
no `setpgid`, so only the browser pid is signalled. That is why leftover
headless browsers need the manual `pgrep -f "rod/user-data" | xargs kill` above.
`Launcher#launch` has no timeout on purpose: a browser that never prints a
DevTools URL now waits until the process exits or the context cancels, exactly
like go-rod, so a wedged browser hangs instead of failing fast. Do not run
`scripts/stress_live_specs.sh` (or any parallel browser work) at the same time as
`make test`: the extra load pushes the suite from ~2:00 to 5-8 minutes and makes
Chrome itself drop connections mid-example, which looks like a port bug. On
2026-11-17 three `chiasmus` runs from another checkout kept the load average
above 12 for hours; a full suite then took 12 minutes and
`TestScrollScreenshot` exhausted its compositor retries even though it passes in
isolation. Chrome also bypasses a proxy for loopback targets even with
`--proxy-bypass-list=<-loopback>`, so a proxy example or spec that must see a
`127.0.0.1` request has to make the proxy serve the origin (an unresolvable host
such as `proxy-test.invalid`), which is what
`examples/compare-chromedp/proxy/main.cr` does. Re-run before blaming a change. A
killed or aborted spec run can also
leave its headless browsers behind (`pgrep -f "rod/user-data"`); they keep the
machine busy, and `TestScrollScreenshot` then fails with `-32000 Unable to
capture screenshot` even on a pristine tree — `pgrep -f "rod/user-data" | xargs
kill` clears them. Keep
browser profiles out of `./temp`: on the exFAT checkout Chrome's AppleDouble
`._*` sidecars appear in `readdir` but `FileUtils.rm_rf` cannot unlink them, so
`Launcher#cleanup` silently leaves the profile behind (use `Dir.tempdir`). The
same sidecars break naive directory traversals: `strip_first_dir` has to ignore
`._*`/`.DS_Store` or a managed download leaves `bin_path` dangling (Phase 22), and
the Makefile's `check-examples`/`examples` rules filter them out of their `find`
calls (they also fool `find`: the phantom `._main.cr` entries are listed and even
`crystal build --no-codegen` on them exits 0).
A live spec that starts a CDP flow in a detached fiber (`spawn { ... }`) must
await it before the example ends (e.g. `done.receive`), otherwise the pooled
browser can go back with a domain still enabled and the next example's
navigations stall — that is what made `spec/live_browser_pool_spec.cr` fail
after the live auth test was added (Phase 43). A stub-only upstream test can hide
a whole broken path: `TestHandleAuth` was "ported" against stubs while
`handle_auth` could never complete a real challenge (`Fetch domain is not
enabled`); port the live test first. A *vacuous* stub-only test hides one just as
well: Phase 51's `#scroll_into_view` example passed for months because its stub
element overrode the exact `evaluate` overload the buggy path used, and Phase
52's overlay examples stubbed `overlay` itself, so the missing removal was never
exercised. Assert the CDP traffic (or the returned helper), not just that no
exception was raised. Two concurrent `crystal spec` runs on this machine can
also make a run report a foreign example list (once: `4458 examples` in 24 s
including `../dataframe/spec/...`) because they share the Crystal cache binary;
re-run before reading numbers into a count.

**Porting traps found while auditing** (each cost a phase; check them when a Go
symbol "already exists" but misbehaves):

- `<-ch` on a *closed* channel is an immediately-ready branch in Go, but
  Crystal's `Channel#receive` raises `Channel::ClosedError`. Any channel that can
  be closed (a context's `done`, a subscription hub's shutdown signal) must be
  awaited with `receive?` — Phases 23 and 24 were both this bug.
- A bare `raise` (re-raise) inside a class that defines `method_missing` is
  captured by the macro and fails to compile at the *call* site
  (`undefined method 'raise'`). `Element#must_interactable` shipped unusable
  because of it (Phase 27). Name the error: `raise ex`.
- `abs` on geometric sums hides winding order: Go's `DOMQuad.Area` is signed and
  `OnePointInside` filters on `Area() >= 1` (Phase 30).
- A stub spec that only asserts *recorded options* proves nothing about real
  calls: `Element#parents` (Phase 47) and `Element#get_xpath` (Phase 48) both
  "passed" while answering `[]`/`"/"` for every real page. When a method runs JS
  that uses `this`, check that it goes through the element's `evaluate`/`wait`
  (which bind `this`) and not `@page.evaluate` — and cover it with a live spec.
- Enabling a CDP domain is state, not a call: go's `EnableDomain`
  (`states.go:60-73`) skips `*.enable` when the registry already has it and makes
  the restore a no-op. Unconditional `enable`/`disable` pairs disable a domain
  someone else still needs (Phases 57 and 58).
- Go options are `bool`/`int` with `json:",omitempty"`, so a zero never reaches
  the wire. The port's proto fields are `Bool?`, so passing an explicit `false`
  breaks any field whose CDP default is `true` (`fromSurface`, Phase 54) and
  sends noise elsewhere (`callFunctionOn`, Phase 55).
- Element operations run in the element's context (`el.page.Context(el.ctx)`,
  15 sites in `element.go`). A method that calls `@page.x` directly ignores an
  `Element#timeout`/`#context` clone (Phase 56).

This is a curated feature roadmap, not a generated dump. The live ledger is the
Porting SQLite store (`plans/project/`, gitignored); `plans/inventory/go_baseline.json`
is its committed seed and reviewable export. `go_port_inventory.tsv` is the
frozen pre-adoption ledger retained only as provenance.
