# Handoff Snapshot — 2026-11-23

> **Status: archived snapshot.** This is the full **Where we are** block as of
> 2026-11-23. It predates the 2026-12-23 Porting SQLite ledger adoption; gate
> commands and ledger paths mentioned here are historical. The live handoff is
> [plans/parity.md](../../plans/parity.md).

## Where we are

**Current focus:** nothing in flight. The tree is clean and pushed, every gate is
green. The last *feature* commit is Phase 69 (`Browser#page` accepts go's
`Target.createTarget` options, so `newWindow`/`background`/`forTab` and the
browser context are forwarded instead of being hard-coded to nil); the six
commits after it are repo hygiene, not phases:

- `docs: repair the examples and document the recent port work` — 7 of 29
  examples still used the pre-port `Rod::Lib` namespace and had not compiled in a
  long time; added `examples/page-options/main.cr` and the `make check-examples`
  gate, plus docs for the element-context and tracing rules.
- `build: add an incremental make examples target` — per-example binaries under
  `temp/examples/`, rebuilt only when the example's own `.cr` files or any
  `src/**/*.cr` file is newer (`make example EXAMPLE=compare-chromedp/click` for
  one).
- `examples: print plain output and restore the click trace` — examples print
  with `puts` instead of Crystal `Log` (`INFO - …` prefixes), and the click
  example chains `trace(true)` like upstream.
- `build: narrow example rebuild triggers` — `make examples` rebuilds a binary
  only when that example's own `.cr` files or any `src/**/*.cr` file is newer;
  the shard manifest no longer forces a full rebuild, and
  `e2e-testing/setup.cr` now rebuilds the `calculator` example that requires it.
- `examples: spell calls with the bang aliases` — all 30 example files call the
  browser/page/element DSL as `connect!`/`page!`/`element!`/`click!` instead of
  `must_*` (same `method_missing` route, so behavior and tracing are unchanged);
  `Rod::Util::Launcher.resolve_url!`/`new_managed!`/`client!` and
  `Pool#get!` were added as explicit one-line delegates so the launcher and pool
  call sites convert too.
- `build: adopt the parity skill's scripts and tree-sitter ids` — `scripts/` now
  forwards to the installed skill (no copied implementation), `make` pins
  `PORT_PARSER=tree-sitter`, and the curated ledger plus both snapshots were
  re-based from the regex id vocabulary to Chiasmus' native labels
  (`struct`→`class`, `func`→`function`, `type`→`interface`). The checker now
  validates every `crystal_refs` file, which surfaced 207 stale `src/rod/lib/*`
  refs (remapped to `src/rod/util/*`) and 4 `N/A` cells (now `-`).

The element-context audit (56/62/63), the `gson.Int` sweep (64), the trace-site
sweep (65), the `Element.Wait*` timing sweep (66), the swallowed element errors
(67), the stream-reader error flow (68), the page-creation options (69) and the
examples/docs/builder pass are closed.

To confirm the baseline in a new session: `make format && make lint` (seconds),
`make check-examples` (~40 s, no browser), then `make test` (~2m). Before a full
run, clear stray headless browsers left by an aborted run —
`pgrep -f "rod/user-data" | xargs -r kill -9`; they push the live specs into
their documented load flake (see Gotchas). Do not run any other browser work (a
scratch `crystal run`, another checkout's specs) while `make test` runs: it fails
`spec/launcher_launch_parity_spec.cr:18`, `spec/live_browser_parity_spec.cr:1464`
and `spec/live_browser_pool_spec.cr:144` on a busy machine (plus
`spec/live_browser_parity_spec.cr:1457`, the `TestHijackMockWholeResponse`
example, which errored once under a full-suite run and passes in isolation),
none of which are real failures.

Phases 23-69 all came from *auditing `vendor/rod` area by area*: every exported
Go API is `ported` (inventory 5603 `ported` / 54 `skipped` legacy protocol rows /
244 `intentional_divergence`, of which 233 are unexported helpers tree-sitter now
discovers), and the only four `N/A` test rows are upstream `t.Skip`s, so new
work has to be found by comparing behaviour. Next up item 1 keeps the recipes
that found those 47 phases, plus the list of areas already swept, so a fresh
session can pick up without re-deriving any of it.

**Last commit:** the last *feature* commit is Phase 69 (`port: forward page
creation options like go`), followed by the six hygiene commits listed above;
`git log --oneline -7` shows the current head. This block is current as of that
head — no work is in flight.

**Gates (2026-11-23, after the tree-sitter migration):** `make format` pass ·
`make lint` pass (241 files) · `make check-examples` pass (30 example files) ·
`make test` pass (761 examples, 0 failures) · parity checks pass under
tree-sitter (5604 source items in the inventory, 5604 API items, 1489 test-scope
items, 297 curated `test` rows) · upstream Go suite: 8/9 packages pass,
`go-rod/rod` main package has browser-timing failures (see Next up).

**Next up:**

1. **[code, red-green] Next parity phase — the audit queue is empty; use these
   recipes.** Every exported symbol is `ported` (inventory: 5603 `ported` / 54
   `skipped` / 244 `intentional_divergence` — of which 233 are unexported
   helpers tree-sitter now discovers; tests: 297 `ported`, the only four `N/A`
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
     hard-coded `Target.createTarget` options (69). `Key.Encode` payloads match
     (Phase 38).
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

**Loop checklist** — what "done" means for every phase (AGENTS.md is the
authority):

1. red-green: the new spec fails for the intended reason before the fix (stash
   the src change and watch it fail, or write the spec first);
2. `make format`, `make lint`, `make test` (~2m30s, 761 examples),
   `make check-examples` (every example compiles) and
   `make check-go-port-inventory` / `check-go-source-parity` /
   `check-go-test-parity`;
3. `plans/parity.md`: new Phase entry + **Where we are** + **Next up** updated;
4. `CHANGELOG.md` `Unreleased` entry (`Added`/`Changed`/`Fixed`);
5. ledger rows the change touched (`crystal_refs` / notes), or an
   `intentional_divergence` row when the port deliberately differs;
6. one `port: ...` commit (what changed, divergences, gate results, upstream
   `d38c753`) and `git push` — never leave a finished phase for the next loop.

**Gotchas:** parity discovery runs tree-sitter through the installed
`cross-language-crystal-parity` skill (see AGENTS.md > Parity tooling). A
manifest-vs-discovery mismatch is a real gate failure now: refresh the
source/test snapshots with `make generate-go-source-parity` /
`generate-go-test-parity`, or re-base the curated ledger by hand — never hide a
failure with `PORT_PARSER=regex`. `make generate-crystal` is not reproducible by
default (`--latest`); pin `CDP_CHROMIUM`/`CDP_V8` (Phase 8 records the working
pair).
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

This is a curated feature roadmap, not a generated dump. Generated manifests
(`go_source_parity.tsv`, `go_test_parity.tsv`) are reference snapshots;
`go_port_inventory.tsv` is the day-to-day ledger.
