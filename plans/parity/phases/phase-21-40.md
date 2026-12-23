# Phases 21–40 (Archived Snapshot)

> **Status: archived snapshot — completed.** This page preserves evidence for phases 21–40 (launcher, cancellation, error matching, timing, hijack, input, find/lookup fixes).
> No open items: all phases below are done. Current work and next steps live in
> [plans/parity.md](../../parity.md).

### Phase 21 — Launcher output contract (issue `rod.003`) ✅

Verified both claims in the reported issue against `vendor/rod` and the port:

- **Launch logging (true).** `Launcher#launch` emitted
  `@logger.info { "Launching browser: ..." }` through a
  `Log.for("rod.launcher")` whose default backend writes INFO to stdout, and the
  launcher carried a `::Log` logger with no upstream counterpart. go-rod's
  launcher logger is `io.Discard` (`launcher.go:120`), filled only by
  `Launcher.Logger(w)` (`launcher.go:403`), which `setupCmd` wires as
  `io.MultiWriter(l.logger, l.parser)` for stdout *and* stderr
  (`launcher.go:514-515`), so `rodney start` prints only its own two lines.
  `Browser`'s download logging is *not* a divergence: go-rod's
  `Browser.Logger` defaults to stdout (`browser.go:107`) and `fetchup` prints
  progress there, so the port keeps its `Log.for("rod.launcher")` download
  lines.
- **Managed-download `bin_path` on macOS (false).** `Browser#download` already
  ends with `strip_first_dir` (go `browser.go:150`), and the existing
  "downloads and extracts browser archive, stripping top-level directory" spec
  covered it, so `<dir>/Chromium.app/Contents/MacOS/Chromium` is correct and no
  download-then-`File::NotFoundError` exists. A new spec now pins that claim
  end to end instead of leaving it implicit.
- [x] `src/rod/util/launcher.cr`: dropped the launch INFO line and the
      launcher's `::Log` logger; `Launcher#logger(io)` stores a sink and
      `output_sinks` builds one `IO::MultiWriter` per stream, so the parser
      always sees the DevTools URL and the caller's IO sees browser output only
      when set.
- [x] `src/rod/util/leakless.cr`: `Launcher#command` takes an `output` sink and
      wires both streams instead of leaving the browser's stdout on an unread
      pipe, which would block the browser once the pipe buffer filled.
- [x] Red-green `spec/launcher_parity_spec.cr`: "forwards browser stdout and
      stderr to the logger sink without logging the launch" (fails while the old
      INFO line exists), "forwards browser output to the logger sink on the
      leakless path", and "resolves bin_path inside the stripped
      managed-download layout" (fails when `strip_first_dir` is removed).
- [x] Gates: `make format`, `make lint` (240 files), `make test` (622 examples,
      0 failures) and `make check-go-*` pass.

**Intentional divergence:** `Launcher#logger=(::Log)` was removed together with
the logging it fed — go-rod's API is `Logger(io.Writer)` only. A consumer that
silenced the line (`launcher.logger = Log.new(...)`, the reported
`Webb::CLI.cmd_start` workaround) must delete that workaround; there is nothing
left to silence.

---

### Phase 22 — Issue triage: `wait_stable` request idle + exFAT strip ✅

Triaged every file in `temp/issues/` against `vendor/rod` and the port:

- **rod.001 (Crystal `HTTP::Server` has no CONNECT upgrade) — not actionable
  here.** The report is about `webb _proxy` (go-rod's `rodney` `proxyConnect`,
  `main.go:1895-1946`). This repo does not port `rodney` — the ledger has no
  `rodney` rows and `src/` has no proxy server — so the gap lives in the
  consumer's CLI plus Crystal stdlib, not in `dsisnero/rod`.
- **rod.002 (`wait_stable` waits a duration instead of the request queue) —
  true.** go-rod's `WaitStable` runs `WaitLoad`, `WaitRequestIdle(d, nil, nil,
  nil)()` and `WaitDOMStable(d, 0)` concurrently (`page.go:821`); the port
  spawned `wait_duration(d)` for the middle branch, and `wait_request_idle`
  existed but was never called.
- **rod.003 item 1 (launch log on stdout) — resolved by Phase 21 (`1f7636a`).**
  Its "remaining" claim is wrong: go-rod's `Browser.Logger` defaults to
  `log.New(os.Stdout, "[launcher.Browser]", ...)` (`browser.go:107`) and is
  handed to `fetchup` (`browser.go:140`), so download progress on stdout is
  upstream behavior. The port keeps its download INFO lines; only the
  launcher's own launch line was spurious.
- **rod.003 item 2 (exFAT skips `strip_first_dir`) — true and reproduced on this
  checkout.** On the exFAT volume `unzip` writes AppleDouble sidecars next to
  every extracted entry (`._chrome-mac`, `._Chromium.app`, `._Contents`), so
  `Dir.children(dir)` returns two entries and the single-entry guard skipped the
  strip, leaving `bin_path` dangling. The sidecars are readdir phantoms: a
  `File.rename` of one fails with `File::NotFoundError`, and they disappear with
  the entry they describe.

- [x] `src/rod/page.cr`: `Page#wait_stable` calls
      `wait_request_idle(d).call` instead of `wait_duration(d)`, matching
      `page.go:821`.
- [x] `src/rod/util/launcher.cr`: `strip_first_dir` ignores AppleDouble
      (`._*`) and `.DS_Store` entries when counting *and* moving children, and
      keeps the strict single-real-entry guard otherwise.
- [x] Red-green `spec/page_wait_parity_spec.cr` ("waits for load, request idle,
      and DOM stability like go-rod" fails on the old `wait_duration` branch) and
      `spec/launcher_parity_spec.cr` ("strips the top-level directory even when
      macOS sidecars sit next to it" fails with the strict guard; "does not strip
      when the download directory holds several real entries" keeps the guard
      honest).
- [x] End-to-end on this exFAT checkout (local zip server, `root_dir` under
      `temp/`): before the fix the download dir held `["._chrome-mac",
      "chrome-mac"]` and `bin_path` did not exist; after the fix it holds
      `["._Chromium.app", "Chromium.app"]` and the binary is there.
- [x] Gates: `make format`, `make lint` (240 files), `make test` and
      `make check-go-*` pass.

**Intentional divergence:** `fetchup.StripFirstDir` is strict about
`len(entries) == 1`; ignoring macOS metadata is a host-environment shim for this
exFAT checkout, not a behavior go-rod has. It is inert on APFS/HFS+ and on Linux,
where no `._*` entries are produced.

---

### Phase 23 — `IdleCounter#wait` observes cancellation ✅

Reviewed `7356dd8` ("port: let IdleCounter#wait observe cancellation") against
`vendor/rod`:

- Go's `IdleCounter.Wait` selects on `<-ctx.Done()` / `<-de.tmr.C`
  (`lib/utils/utils.go:218-229`). A cancelled Go context's `Done()` is a
  **closed** channel: the receive returns immediately, no panic. Crystal's
  `Rod::Context#cancel` closes `@done` (`context.cr:79`) and `Channel#receive`
  on a closed channel **raises** `Channel::ClosedError`, so the port's bare
  `receive` was a translation bug, not a parity difference. `receive?` (nil on
  close) is the faithful mapping and is already what `page.cr`, `browser.cr`,
  `cdp/client.cr` and `context.cr` use for the same channel.
- `spec/utils_sleeper_spec.cr` already covered Go's `ctx.Cancel();
  ct.Wait(ctx)` case, but only through the `cancelled?` pre-check before the
  select; the new example covers the cancel-while-blocked race, which is the
  path that raised.

- [x] `src/rod/util/utils.cr`: `wait` selects on `ctx.done.receive?`.
- [x] Red-green `spec/utils_sleeper_spec.cr` "returns without raising when the
      context is cancelled while waiting": with `receive` it fails with
      `Channel::ClosedError`; green now, and stable over five runs.
- [x] Gates re-run here: `make format`, `make lint` (240 files), full
      `make test` (626 examples, 0 failures), `make check-go-*` pass.

**Latent, not reachable today:** `Goob::Pipe#write` (`src/rod/goob.cr:24`) also
selects on a *closed* done channel with a bare `receive`. Its only caller
(`Browser#init_events`, `browser.cr:438`) rescues `Channel::ClosedError` and
breaks, so it was contained; Phase 24 fixed it.

---

### Phase 24 — Event hub survives a closed `done` channel ✅

Last item of the "closed channel" class found in Phase 23. `Goob` ports
`github.com/go-rod/goober`, which rod pulls in as a module dependency rather than
a vendored package, so there is no `vendor/rod` file to pin against; its
`pipe.Write` is `select { case p.wait <- struct{}{}: case <-p.done: }`, and Go's
`<-p.done` is an immediately-ready branch that simply returns once `done` closes.

- Red-green `spec/goob_observable_spec.cr` (new): publish once to fill the pipe's
  one-slot signal buffer, close `done`, then publish again. With the buffer full
  the done branch is the only ready one, so the old code raised deterministically
  (8/8 runs) at `src/rod/goob.cr:22`; the spec is green now.
- [x] `src/rod/goob.cr`: `Pipe#write` and both `Pipe#run_loop` selects use
      `done.receive?`; `Observable#subscribe`'s cleanup awaits `done.receive?`
      instead of rescuing `Channel::ClosedError`.
- [x] `docs/coding-guidelines.md`: records the trap — Go's `<-ch` returns on a
      closed channel, Crystal's `Channel#receive` raises, so closed-capable
      channels need `receive?`; bare `receive` stays where a close must fail
      loudly (Go panics on a send to a closed channel).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (627 examples, 0 failures), `make check-go-*` pass. Two
      `spec/live_browser_parity_spec.cr` examples failed once under load and pass
      in isolation (56/56 twice) and in the following full run — the documented
      Chrome-timing flakiness, not a port defect.

---

### Phase 25 — Manager logging matches `manager.go` ✅

`Manager#logger` was a Crystal `::Log` property (not go-rod's `utils.Logger`
shape) that nothing ever wrote to, so the four management events go-rod logs
through `Manager.Logger` were missing.

- Go: `Logger utils.Logger` defaulting to `utils.LoggerQuiet` (`manager.go:118,
  141`), writing `Launch <url> <options>` then `Close <url>` around the proxied
  connection (`manager.go:190-191`) and `Killed PID: <n>` / `Removed <dir>` in
  cleanup (`manager.go:203,209`).
- [x] `src/rod/util/launcher.cr`: `Manager#logger` is now
      `Rod::Util::Utils::Log` defaulting to `Utils.logger_quiet` (the port's
      Println adapter), and the manager emits all four lines with Go's argument
      shape, including the caller's raw options JSON.
- [x] Cleanup parity while wiring the logs: `cleanup_managed_launcher` skips the
      profile removal *and* the exit wait when `--rod-keep-user-data-dir` is set
      (Go's `Manager.cleanup` only calls `l.Cleanup()` inside
      `if !KeepUserDataDir`), and the three ways a connection can end (client
      close, upstream close, the run fiber's `ensure`) funnel through one
      idempotent `shutdown`, so kill/remove/log happen once like Go's single
      `defer`.
- [x] Red-green `spec/launcher_parity_spec.cr` "logs launch, close, killed pid
      and removed dir like go's manager": red with no logger call (no `Removed`
      line within 15 s), green now; asserts the order Launch → Close → Killed
      PID → Removed, that `Close` repeats the launched URL, that `Killed PID:`
      carries a number and `Removed` names the profile dir. Stable over three
      runs.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (628 examples, 0 failures), `make check-go-*` pass.

---

### Phase 26 — Context deadlines follow Go's `context.Context` rules ✅

`Rod::Context` said it was "modeled after Go's context.Context but simplified",
and the simplification was observable: `deadline` was a plain per-instance
property, so

- a nested timeout **extended** the parent's budget instead of being capped by
  it, and
- any derived context (`with_value`, `with_cancel`, which is what
  `Page#timeout` builds on top of `with_timeout`) reported **no deadline at
  all**, so `deadline_remaining`/`timeout_remaining` — the caps used by
  `Page#retry_finding` and `Element#wait_interactable` — silently fell back to
  the caller's timeout.

Go: `context.WithTimeout` is `WithDeadline(now+d)`, and `WithDeadline` keeps the
parent deadline when it is sooner (`if cur, ok := parent.Deadline(); ok &&
cur.Before(d) { return WithCancel(parent) }`); `Context.Deadline` walks the
parent chain.

- [x] Red-green `spec/context_spec.cr`: "caps a nested timeout at the parent's
      deadline" (red: 10 s instead of 50 ms), "reports the inherited deadline
      through a derived context" (red: `deadline_remaining` nil, and
      `timeout_remaining(5.seconds)` returning 5 s), plus guards that the
      shorter of the two deadlines wins and that contexts without a deadline
      still report none.
- [x] `src/rod/context.cr`: `deadline` is now an inheriting getter over the
      parent chain (the owning instant stays in `@deadline`), `deadline_remaining`
      reads that getter, and `with_timeout` caps its deadline at the parent's and
      skips its own timer when the parent wins — the parent listener cancels the
      child with the parent's error, exactly like `WithCancel(parent)`.
- [x] Regression the change exposed: with the deadline finally visible,
      `Page#retry_finding` reported `NotFoundError "Element not found within 5s"`
      when the *context* ran out first. It now prefers the context error, which
      is what go-rod's `utils.Retry` returns through the sleeper. The existing
      `spec/page_element_timeout_parity_spec.cr` "respects context timeout while
      polling for missing elements" caught it and pins it.
- [x] `spec/page_element_timeout_parity_spec.cr`: "cannot extend an outer timeout
      with a nested one (Go WithDeadline parity)".
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (633 examples, 0 failures), `make check-go-*` pass.

---

### Phase 27 — Error matching follows `errors.Is` (`unwrap`) ✅

`error.go` defines `Unwrap()` on `TryError`, `InvisibleShapeError`,
`CoveredError` and `NoPointerEventsError`, so `errors.Is(err,
&rod.NotInteractableError{})` matches any of the three interactability errors.
The port shipped `unwrap` methods but `Rod.is?` only walked `cause`, and
`Element#must_interactable` classified with `rescue ex : NotInteractableError`,
which cannot match a *sibling* class.

- Red-green `spec/error_spec.cr`: "follows unwrap like go's errors.Is" (red:
  false for all three), "follows a chain of unwraps" (red through `TryError`),
  plus a guard that the concrete type still wins over unrelated classes.
- [x] `src/rod/error.cr`: new `Rod::Unwrappable` (Go's `Unwrap` interface),
      included by the four error classes; `Rod.is?` now checks the concrete type,
      then `unwrap`, then `cause`.
- [x] `src/rod/must.cr`: `Element#must_interactable` uses
      `Rod.is?(ex, NotInteractableError)` (`must.go:794`), so `CoveredError`,
      `InvisibleShapeError` and `NoPointerEventsError` return `false` like Go
      instead of raising.
- [x] Latent bug found while testing it: the method **could not compile at all**.
      `Element` defines `method_missing` (the `foo!` alias macro), which captures
      the bare re-`raise` at the end of the rescue chain, so any call site failed
      with `undefined method 'raise' for …`. `raise ex` fixes it; it is the only
      bare `raise` in `src/` (`src/rod/must.cr:712`) and the two other
      `method_missing` classes (Browser, Page) have none.
- [x] Red-green `spec/element_spec.cr`: "returns false for every
      not-interactable error like go-rod" (compile error before), "returns true
      when the element is interactable", and "raises other errors".
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (639 examples, 0 failures), `make check-go-*` pass.

---

### Phase 28 — Lookup misses are `ElementNotFoundError` ✅

go-rod raises `*ElementNotFoundError` (`"cannot find element"`) from every
lookup, and `query.go` classifies with `errors.Is(err, &ElementNotFoundError{})`
(`query.go:107,119,131,450,462,471,480`). The port had two unrelated classes:
`NotFoundError` (`"Element not found"`, raised by `Page#retry_finding`) and
`ElementNotFoundError`, which nothing raised outside specs — so go-rod code
matching `Rod.is?(err, Rod::ElementNotFoundError)` never fired.

- [x] Ring-fenced as Next up item 5 in Phase 27 and landed here with its own
      red-green pass, because the change moves the exception type every miss
      raises.
- [x] `src/rod/types.cr`: `ElementNotFoundError` moved next to `RodError` with a
      Go-compatible default message, and `NotFoundError` now subclasses it (the
      class had to move: `error.cr` already requires `types.cr`, so the reverse
      would be a require cycle). The port-specific detail message
      ("Element not found within 5s", `cause`) is kept — matching is by class.
- [x] `src/rod/page.cr`, `src/rod/query.cr`: every not-found classification now
      matches the base type (`has`, `has_x`, `has_r`, `element_optional`, the
      `element_by_*` pass-throughs and the query-branch retry), like Go's
      `errors.Is`.
- [x] Red-green: `spec/error_spec.cr` "is the base type of the port's lookup
      miss" (red: not an `ElementNotFoundError`) and
      `spec/page_element_timeout_parity_spec.cr` "reports a lookup miss as
      ElementNotFoundError like go-rod" (red: got `NotFoundError`), which also
      keeps `err.is_a?(NotFoundError)` for the port's own callers.
- [x] Guards: `ElementNotFoundError#is?(NotFoundError)` stays false (the base
      does not match the subclass) and the Go message is unchanged.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (641 examples, 0 failures), `make check-go-*` pass.

---

### Phase 29 — Header-less managed launches work like `manager.go` ✅

`Manager#call` answered **501** (`[rod-manager] websocket launch not
implemented`) to a websocket upgrade that carried no `Rod-Launcher` header, and
an existing spec pinned that stub. Go's `Manager.launch` treats the header as
optional: `options := r.Header.Get(HeaderName); if options != "" { l.Flags = nil;
json.Unmarshal(...) }` (`manager.go:172-178`), so a header-less upgrade launches
with `New()`'s default flags.

- [x] Red-green `spec/launcher_parity_spec.cr` "launches with the default flags
      when the caller sends no options header": the 501 spec is gone, replaced by
      a real managed launch over a header-less socket (`ws.connect(url)` with no
      headers) that runs `Browser.getVersion` through the proxy. Red before the
      change (handshake failed on the 501), green now.
- [x] `src/rod/util/launcher.cr`: the launcher is always created and only has its
      flags cleared/replaced when options are present, matching Go's guard.
      `before_launch` still runs, so the manager's path protection keeps applying.
- [x] `Launch` logging passes the (possibly empty) options straight through, as
      Go does.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (641 examples, 0 failures), `make check-go-*` pass.

---

### Phase 30 — Quad area keeps its sign like `proto.DOMQuad.Area` ✅

go-rod's `DOMQuad.Area` (`lib/proto/a_patch.go:90-100`) returns the shoelace sum
`/ 2` **without** an absolute value, and `DOMGetContentQuadsResult.OnePointInside`
only accepts quads with `q.Area() >= 1` (`a_patch.go:107-117`), so a
clockwise-wound quad is treated as having no visible shape. Both copies in the
port took `abs`: the hand-written `Rod::Util::Quad` (used by
`Element#interactable`) and the generated `Cdp::DOM` helpers, so a clockwise quad
still produced a center point.

- [x] Red-green `spec/cdp_dom_quad_parity_spec.cr`: "keeps the sign of the
      shoelace area like go's DOMQuad.Area" (red: `1.0` instead of `-1.0` for a
      clockwise unit square, in both implementations) and "skips clockwise quads
      in one_point_inside like go" (red: a point instead of `nil`).
- [x] `src/rod/util/quad.cr`, `src/cdp/dom/dom.cr` and the `pdlgen` template that
      emits the latter (`src/pdlgen/gen/crystal_extras.cr`,
      `dom_module_helpers`) drop the `abs` with matching comments, so a future
      `make generate-crystal` stays a no-op. The generation no-op check itself is
      still blocked on the Chromium PDL fetch (Next up item 3).
- [x] The ported Go cases are unchanged (`Area()` of `0` and `1`, the `rect`
      `Center`, the three-quad `OnePointInside`/`Box` example), so this only
      touches the winding case Go never tested explicitly.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (643 examples, 0 failures), `make check-go-*` pass.

### Phase 31 — `Element.Wait*` retries through the page sleeper ✅

go-rod's wait helpers are one-liners over `Element.Wait` (`element.go:608-636`):
`WaitVisible`/`WaitInvisible` pass `evalHelper(js.Visible)`/`evalHelper(js.Invisible)`,
`WaitEnabled`/`WaitWritable` pass `Eval('() => !this.disabled')`/`Eval('() => !this.readonly')`,
and `Wait` retries through `page.Context(el.ctx).Sleeper(el.sleeper).Wait(...)`, so
the context deadline and the chained sleeper decide when to stop. The port polled a
private `wait_for(timeout)` loop instead (fixed 5 s deadline, 10 ms sleep,
`Rod::TimeoutError`), ignoring both, and `visible?` used its own JS (`opacity`
check, no client-rect check) rather than `js.Visible`.

- [x] Red-green `spec/element_wait_parity_spec.cr`: ports of `TestWaitInvisible`,
      `TestWaitEnabled` and `TestWaitWritable` on the pooled browser, plus
      "matches go's js.Visible for opacity and zero-size elements" (red:
      `opacity:0` reported invisible while a zero-size fixed box reported
      visible), "retries wait_visible through the element sleeper like go's
      Element.Wait" (red: `Rod::TimeoutError` after 5 s instead of
      `MaxSleepCountError`) and "surfaces the context deadline from
      wait_visible" (go: `DeadlineExceededError`).
- [x] `src/rod/element.cr`: the four helpers lost their `timeout` argument (go has
      none), delegate to `Element#wait`, and `private wait_for` is gone.
      `visible?` now evaluates `eval_helper(JS::VISIBLE)`, so the predicate and
      the wait agree again.
- [x] `spec/element_spec.cr`: unit coverage asserts each helper's `Page#wait`
      call, the `this` binding and the exact JS predicate (`/* visible:`,
      `/* invisible:`, `() => !this.disabled`, `() => !this.readonly`); the stub
      overrides dropped the removed `timeout` parameter.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (649 examples, 0 failures), `make check-go-*` pass.

### Phase 32 — Lookup probes use `NotFoundSleeper` like go-rod ✅

go-rod separates "look once" from "wait for it": `Page#Has`, `Element#Has`,
`Element#ElementByJS` and every `RaceContext` branch go through
`NotFoundSleeper` (`error.go:63-68`, `query.go:105-138`, `query.go:460-508`,
`query.go:438-457`), so a miss fails on the first attempt instead of waiting out
the page timeout. Elements also inherit their page's `ctx` and `sleeper`
(`ElementFromObject`, `page.go:947-953`). The port retried every one of those
with the page's own sleeper, and `Element.new(obj, page)` reset the context to
`Context.background`: `page.has("#missing")` blocked for the full 5 s query
timeout, `el.has("#missing")` never returned (a 2 s element timeout did not
apply because the lookup ran on the page context), a `Race` burned 5 s per
missing branch, and `Rod.not_found_sleeper` returned a bare proc that could not
be installed through `Page#sleeper` at all.

- [x] Red-green `spec/query_probe_parity_spec.cr`: live `page.has`/`el.has` miss
      timing (red: 5 s and a `DeadlineExceededError`), an element-level lookup
      that must raise `ElementNotFoundError` instead of hanging (red: still
      running after 10 s), `Race` branch timing (red: 5.01 s), and elements
      inheriting the page deadline/sleeper; unit cases assert the probe sleeper
      (`ElementNotFoundError` after one miss), the chained sleeper on the found
      element and `elements_by_js` running in the element context.
- [x] `Rod.not_found_sleeper` is the factory shape Go's `NotFoundSleeper` has
      (`func() utils.Sleeper`), so `page.sleeper(Rod.not_found_sleeper)` works.
- [x] `Page#has`/`has_x`/`has_r` probe with it and hand the found element
      `el.sleeper(@sleeper)`; `Element#element_by_js` probes in
      `page.Context(el.ctx)` and chains `el.sleeper`;
      `Element#elements_by_js` runs in the element context;
      `RaceContext#do` gives branches the probe page and the winner the page
      sleeper.
- [x] Elements built by `element_from_object` (and `elements_by_js`,
      `refresh_iframe_element`, `Element#shadow_root`) inherit the page's `ctx`
      and `sleeper`. (Corrected in Phase 62: go hands `Element#shadow_root` the
      *element's* `ctx` via `el.page.Context(el.ctx)`.)
- [x] `spec/query_has_parity_spec.cr` and `spec/query_race_parity_spec.cr`
      compare the returned clone's `object` (go returns `e.Sleeper(...)` too) and
      assert the chained sleeper; `spec/page_elements_query_parity_spec.cr`
      answers the per-element `jsCtxIDByObjectID` calls go makes in
      `ElementFromObject`.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (657 examples, 0 failures), `make check-go-*` pass.

### Phase 33 — `wait_interactable` retries like go's `Element.WaitInteractable` ✅

go-rod's `WaitInteractable` is `utils.Retry(el.ctx, el.sleeper(), ...)`
(`element.go:587-606`): it scrolls the element into view, calls `Interactable()`,
retries only on `CoveredError`, and stops on any other error or when the context
or sleeper gives up. The port wrapped the same retry in its own deadline
(`timeout_remaining(5s)`), so a modal that lifts after five seconds surfaced the
`CoveredError` instead of waiting, and `wait_interactable` was the last wait
helper with an invented `timeout` argument.

- [x] Red-green `spec/element_wait_interactable_parity_spec.cr`: a button under
      an overlay that jumps away after 5.6 s (red: `CoveredError` at 5.0 s),
      the fast uncover path, the element deadline
      (`DeadlineExceededError`) and a `CountSleeper` (`MaxSleepCountError`).
- [x] `src/rod/element.cr`: `wait_interactable` lost the `timeout` argument and
      the deadline bookkeeping; it is `Utils.retry(@ctx, @sleeper.call)` with
      `CoveredError` as the only retry case.
- [x] `spec/element_spec.cr`: the stub and the retry spec use the new
      signature, and a new case pins that a non-covered error stops the wait
      after one `interactable` call.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (662 examples, 0 failures), `make check-go-*` pass.

### Phase 34 — Launcher shutdown matches `Launcher.Kill`/`Cleanup` ✅

go-rod's launcher shutdown (`lib/launcher/launcher.go:544-566`, `os_unix.go:12-14`)
sleeps one second, returns when the PID is 0, then sends **SIGKILL** to the
process group (`killGroup`) and SIGKILL to the pid (`p.Kill()`) — never SIGTERM
— and `Cleanup` waits for the browser to exit and removes the `user-data-dir`
unconditionally; `--rod-keep-user-data-dir` is the Manager's concern
(`manager.go:200-208`). The port sent TERM before every KILL and skipped the
profile removal when the keep flag was set.

- [x] Red-green `spec/launcher_shutdown_parity_spec.cr`: a recording launcher
      pins the exact signal set (`[{KILL, -pid}, {KILL, pid}]`, red: four
      TERM/KILL pairs), the `pid == 0` guard, a real process that must die, and
      a profile that must be removed even with the keep flag (red: kept).
- [x] `src/rod/util/launcher.cr`: `kill` sends only `SIGKILL`, through a small
      `private def signal(sig, pid)` seam that ignores "already exited" errors
      like go's `_ = syscall.Kill(...)`; `cleanup` drops the keep-flag check.
- [x] Known limitation (recorded under Gotchas): go-rod starts the browser with
      `Setpgid: true`, so `killGroup(-pid)` reaches Chrome's children. Crystal's
      `Process` has no `setpgid`, so the group signal only lands when the
      browser already leads a group and the per-pid SIGKILL is what reaps it —
      orphaned helpers are why a killed run can leave headless browsers behind.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (666 examples, 0 failures), `make check-go-*` pass.

### Phase 35 — `ElementsByJS` reports go's `ExpectElementsError` ✅

go-rod's `Page.ElementsByJS` (`query.go:206-246`) returns
`&ExpectElementsError{res}` when the evaluated value is not an array, and
`&ExpectElementsError{val}` for an array entry that is not a DOM node — reading
`val.Subtype` unconditionally, so an accessor descriptor (no value) fails too.
Both errors carry the offending remote object so callers can match them with
`errors.Is`. The port raised plain `Exception`s with descriptive messages,
`ExpectElementsError` was never constructed anywhere in `src/`, and an array
entry without a `value` was silently skipped.

- [x] Red-green `spec/page_elements_query_parity_spec.cr` (stub) and
      `spec/query_elements_error_parity_spec.cr` (live): non-array result,
      non-node entry, and a property without a value all raise
      `ExpectElementsError` carrying that object; the array is still released;
      the success path still maps nodes to elements.
- [x] `src/rod/page.cr`: the three cases raise `ExpectElementsError.new(...)`
      (`query.go:212-235`) instead of anonymous exceptions.
- [x] `src/rod/error.cr`: `ExpectElementsError` takes a nilable remote object and
      renders it as `null`, like go's `RuntimeRemoteObject.String` for the
      accessor case.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (669 examples, 0 failures), `make check-go-*` pass.

### Phase 36 — Hijack bodies follow go's `JSONBody`/`Body` ✅

go-rod's `HijackRequest.JSONBody` is `gson.NewFrom(ctx.Body())`
(`hijack.go:290-292`), which answers a null JSON when the body is not JSON, and
`HijackResponse.Body` is `string(ctx.payload.Body)` (`hijack.go:340-343`), so the
payload is the only source of truth. The port called `JSON.parse` directly (any
plain-text POST raised `JSON::ParseException` inside the handler fiber, which
`TestHijack` would have hit with `g.True(ctx.Request.JSONBody().Nil())`), and
kept a parallel `@body_text` field that a `payload=` replacement could leave
stale.

- [x] Red-green `spec/hijack_parity_spec.cr`: a non-JSON, empty and nil body
      answer a null JSON while `[1,2]` and `{"k":"v"}` still parse (red:
      `JSON::ParseException`), and a body written straight to
      `payload.body` is visible through `response.body` (red: `""`).
- [x] `src/rod/hijack.cr`: `json_body` rescues `JSON::ParseException` into
      `JSON::Any.new(nil)`; `HijackResponse#body` base64-decodes `payload.body`
      (falling back to the raw string when it is not base64) and `set_body` only
      writes the payload, so `@body_text` is gone.
- [x] `spec/live_browser_parity_spec.cr`: the `TestHijack` port now also asserts
      go's `ctx.Request.JSONBody().Nil()` for the fixture's plain `"a"` POST.
- [x] Accepted divergences recorded here: `HijackResponse#set_header` matches
      header names case-insensitively (go's exact-name index appends a duplicate
      entry for a differently-cased name, which the port avoids), and
      `HijackRequest#set_context` is a no-op because Crystal's `HTTP::Request`
      has no context to carry.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (672 examples, 0 failures), `make check-go-*` pass.

### Phase 37 — `WaitDownload` restores the previous behavior ✅

go-rod's `Browser.WaitDownload` (`browser.go:504-538`) reads the current download
behavior back with `has := b.LoadState("", &oldDownloadBehavior)`, sets
`allowAndName` for the download directory, and on completion re-applies the saved
behavior (`oldDownloadBehavior.Call(b)`) or `default` when there was none. The
port always forced `default`, so a browser configured with `allowAndName`/`deny`
lost that configuration after every download.

- [x] Red-green `spec/browser_wait_download_parity_spec.cr`: a browser whose
      stored state is `allowAndName`/`/previous` must get it back after the wait
      (red: `default`), while the existing no-previous-state case still asserts
      the `default` fallback.
- [x] `src/rod/browser.cr`: `wait_download` captures the stored
      `Browser.setDownloadBehavior` payload, and `restore_download_behavior`
      rebuilds it through `from_json` (Crystal request types are structs, so the
      payload is read from the state store rather than mutated into the request
      like go's reflective `LoadState`), falling back to `default` when the
      payload is absent or unrebuildable.
- [x] Accepted divergence noted: the port enables Browser-domain download events
      (`eventsEnabled: true`) because it waits on `Browser.downloadWillBegin`/
      `Browser.downloadProgress`, where go waits on the Page-domain events.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (673 examples, 0 failures), `make check-go-*` pass.

### Phase 38 — Input mac mode and `macCommands` parity ✅

go-rod's `IsMac` is `runtime.GOOS == "darwin"` and `Key.Encode` looks editing
commands up with `macCommands[info.Key]` (`lib/input/mac_comands.go:5`,
`keyboard.go:108-111`). The port defaulted `mac?` to `false` on every platform
and carried a single `ArrowDown` row, so on macOS no editing command was ever
emitted and the other reachable keys lost theirs.

- [x] Red-green `spec/input_keymap_spec.cr`: `mac?` must default to the host OS
      (red: `false` on darwin), and `ArrowUp`/`ArrowLeft`/`ArrowRight`/`Escape`/
      `F5`/`Delete`/`Home`/`End`/`PageUp`/`PageDown` must carry go's command
      (red: `nil`), while character keys such as `Enter` (`"\r"`) and `KeyA`
      (`"a"`) stay command-less because go's table keys cannot match them.
- [x] `src/rod/util/input/input.cr`: `@@is_mac` is initialised from
      `flag?(:darwin)`, and `MAC_COMMANDS` is go's reachable subset verbatim
      (the combination rows are documented as unreachable in go).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (675 examples, 0 failures), `make check-go-*` pass.

### Phase 39 — `Pages#find` reports `PageNotFoundError` ✅

go-rod's `Pages.Find`/`FindByURL` (`query.go:76-102`) propagate the per-page
errors and answer `(nil, &PageNotFoundError{})` on a miss, so callers match it
with `errors.Is`. The port returned a nilable `Page?`, which made the miss
indistinguishable from a real page result and left `PageNotFoundError` to the
`must_*` helpers only.

- [x] Red-green `spec/pages_parity_spec.cr`: a miss must raise
      `PageNotFoundError` for both `find` and `find_by_url` (red: `nil`), while
      the hit and the propagated eval-error cases keep their expectations.
- [x] `src/rod/page.cr`: `find`/`find_by_url` return `Page` and raise
      `PageNotFoundError`; `src/rod/must.cr`'s `must_find`/`must_find_by_url`
      now just delegate.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (675 examples, 0 failures), `make check-go-*` pass.

### Phase 40 — `Hijack.LoadResponse` honours `loadBody` ✅

go-rod's `Hijack.LoadResponse` (`hijack.go:224-250`) reads the proxied response
body only when `loadBody` is true (`if loadBody { io.ReadAll(res.Body) }`); the
headers, status and `RawResponse` are always taken. The port called
`HTTP::Client#exec(request)` without a block, and Crystal's non-block form
buffers the whole body before returning, so `load_body: false` downloaded
everything anyway — a hijack handler proxying a large file paid for it.

- [x] Red-green `spec/hijack_parity_spec.cr`: against a server that sends
      headers plus one chunk and then stalls 1.5 s, `load_response(client, false)`
      must return in under a second with `payload.body` nil (red: 1.50 s), while
      `load_response(client, true)` still returns `"startend"`.
- [x] `src/rod/hijack.cr`: `load_response` streams through
      `client.exec(request.req) { |res| ... }` and only drains
      `res.body_io.gets_to_end` when `load_body` is set.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (677 examples, 0 failures), `make check-go-*` pass.
