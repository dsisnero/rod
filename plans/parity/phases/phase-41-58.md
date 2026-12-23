# Phases 41–58 (Archived Snapshot)

> **Status: archived snapshot — completed.** This page preserves evidence for phases 41–58 (auth, load state, shared JS helpers, element context, EnableDomain, capture flags).
> No open items: all phases below are done. Current work and next steps live in
> [plans/parity.md](../../parity.md).

### Phase 41 — `SelectAllText` selects field contents (issue `rod.004`) ✅

`temp/issues/rod.004.md` reported that `Element#select_all_text` selected a
document range (`window.getSelection()` + `range.selectNodeContents`) instead of
go-rod's `js.SelectAllText` (`function(){this.select()}`). Document ranges do not
cover `<input>`/`<textarea>` contents — those live in
`selectionStart`/`selectionEnd` — so nothing was selected and the following
`InsertText` prepended: `"hi"` became `"hello therehi"`, and clearing a field was
impossible. The shard already shipped the correct helper; the method just never
called it. `Element#select_text` had the same gap in shape (hand-written JS, no
user gesture).

- [x] Verified against `vendor/rod`: `SelectAllText` is
      `el.Evaluate(evalHelper(js.SelectAllText).ByUser())` (`element.go:241-254`)
      and `SelectText` is `evalHelper(js.SelectText, regex).ByUser()`
      (`element.go:228-239`).
- [x] Red-green `spec/element_select_all_text_parity_spec.cr` (live): a field
      with `value="hi"` must read `"hello there"` after
      `select_all_text` + `input` (red: `"hello therehi"`), a textarea must read
      `"new"` (red: `"newold"`), and `selectionEnd` must be `3` (red: `0`); the
      `select_text` case keeps its expectations as a guard.
- [x] `src/rod/element.cr`: both methods evaluate the shared helpers with
      `by_user`; the hand-written selection JS is gone.
- [x] `spec/element_spec.cr`: the unit case now pins the helper (`/* selectText:`,
      `/* selectAllText:`) and the user-gesture flag instead of the inline JS.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (682 examples, 0 failures), `make check-go-*` pass.

### Phase 42 — `HandleAuth` restores the Fetch domain like go-rod ✅

go-rod's `Browser.HandleAuth` (`hijack.go:415-455`) tears the domain down with
`disable := b.DisableDomain("", &FetchEnable{})`, turns on auth handling with
`b.EnableDomain("", &FetchEnable{HandleAuthRequests: true})`, and defers
`cancel()`, `disable()`, `enable()` — so whatever Fetch state the caller had
before the auth wait is restored. The port called `Fetch.disable` /
`Fetch.enable` directly and always disabled at the end, which stopped a hijack
router that was running before `handle_auth`.

- [x] Red-green `spec/browser_handle_auth_parity_spec.cr`: with
      `Fetch.enable` already in the browser state, the cleanup sequence must end
      with `Fetch.enable` (red: `Fetch.disable`), while the fresh-browser case
      still ends with `Fetch.disable`.
- [x] `src/rod/browser.cr`: `handle_auth` installs the two restore functions and
      runs them in go's deferred order (`cancel`, disable restore, enable
      restore) from an `ensure`, so the error path cleans up too.
- [x] Follow-up recorded: the upstream `TestHandleAuth` is still only covered by
      this stub spec. A live basic-auth port was attempted in this phase and hit
      `net::ERR_INVALID_AUTH_CREDENTIALS` with an ad-hoc fixture server, so it
      needs the fixture/server shape go-rod uses (`g.Serve` + `BasicAuth`)
      before it can replace the stub — see **Next up**.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (683 examples, 0 failures), `make check-go-*` pass.

### Phase 43 — event waits keep caller-enabled domains (live `TestHandleAuth`) ✅

Porting the live `hijack_test.go::test::TestHandleAuth` exposed a pre-existing
bug rather than a fixture problem: `Browser#wait_event_typed` re-enabled the
event's domain and **always** disabled it in its cleanup, ignoring the browser
state map — go-rod's `eachEvent` uses `b.EnableDomain(sessionID, enable)`
(`browser.go:355-375`), which only enables the domain when it is off and only
restores it then. Inside `handle_auth` that meant the paused-request wait tore
Fetch back down, so `Fetch.continueRequest` failed with
`-32000 Fetch domain is not enabled` and every live basic-auth challenge ended
as `net::ERR_INVALID_AUTH_CREDENTIALS`.

- [x] Red-green: the live `spec/browser_handle_auth_parity_spec.cr` challenge
      flow (server returns 401 + `WWW-Authenticate`, credentials must come back
      as `a:b`) failed with that CDP error before the fix and passes now — the
      initial attempt was misread as a fixture bug and reverted in Phase 42.
- [x] `spec/browser_each_event_parity_spec.cr`: a `wait_event_typed` on a domain
      the caller already enabled must issue neither `Domain.enable` nor
      `Domain.disable` (red: both were sent).
- [x] `src/rod/browser.cr`: `wait_event_typed` consults
      `StateKey(browser_context, session, "<Domain>.enable")` and only enables
      and restores when the domain was off, matching go's `EnableDomain`.
- [x] The live auth example awaits its `handle_auth` fiber before releasing the
      page (`done.receive`), so the pooled browser never goes back with Fetch
      still enabled and later examples' navigations do not stall.
- [x] `spec/live_browser_pool_spec.cr` compares the launch count *after* the
      first borrow instead of `launches_before + 1`: the old form only passed
      when the pool happened to be cold, and failed with `Expected: 8 got: 7`
      (zero new launches, i.e. the sharing it wants) once an earlier example had
      left a warm browser in the free list.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (685 examples, 0 failures), `make check-go-*` pass.

### Phase 44 — `LoadState` copies params, full-page shots restore the browser viewport ✅

`Page#screenshot(full_page: true)` restored the viewport from a page-local
`@viewport_state` that only `Page#set_viewport` wrote. go keeps the params in the
browser state map instead (`oldView := proto.EmulationSetDeviceMetricsOverride{};
set := p.LoadState(&oldView)`, `page.go:437-471`), so a viewport applied through
a raw CDP request is restored too. The port's `LoadState` could not do that: it
only reported presence, because filling a caller's struct through a method
argument loses the assignments (Crystal copies structs at call boundaries).

- [x] Red-green: `spec/live_browser_parity_spec.cr` applies a 700x500 viewport
      with a raw `Emulation.setDeviceMetricsOverride`, takes a full-page shot and
      expects `[innerWidth, innerHeight]` back (twice, so the restored viewport
      is stored again); it answered `[1280, 800]` — the pooled default device —
      before the fix.
- [x] `spec/state_management_spec.cr`: `load_state` copies the stored width,
      height, `deviceScaleFactor` and `mobile`, keeps the caller's values for
      params the payload does not carry, and answers `nil` when nothing is
      stored.
- [x] `spec/screenshot_spec.cr`: the stub page seeds the browser state map and
      asserts the restore request carries the stored params (the old code blindly
      sent `Emulation.clearDeviceMetricsOverride`).
- [x] `src/cdp/cdp.cr` + `src/pdlgen/gen/crystal_templates/root.ecr`:
      `Cdp::Request#apply_state` assigns one field per declared ivar, keyed by
      the field's `JSON::Field` key. The scan is wrapped in `{% verbatim %}`
      because the including type's instance vars are only registered after the
      `include` line. `spec/pdlgen_root_template_parity_spec.cr` pins the
      template and the generated file together.
- [x] **Intentional divergence**: go's `LoadState(sessionID, method) (has bool)`
      fills the caller's request via `reflect.Value.Set` (`states.go:43-52`).
      Crystal cannot, so `Browser#load_state(session_id, req) : T?` returns the
      loaded request and `nil` means "no state" (go's `has`); `Page#load_state`
      delegates. Recorded in the ledger notes.
- [x] `Browser#wait_download` reads the previous behavior with `load_state` and
      re-applies that request, dropping the `saved_state` JSON workaround Phase 37
      needed (`browser.go:504-538`).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (690 examples, 0 failures), `make check-go-*` pass.

---

### Phase 45 — element queries run go's shared `lib/js` helpers ✅

`Element#element`/`#element_x`/`#element_r`/`#elements`/`#elements_x` hand-wrote
their own scripts (`this.querySelector(...)`, `document.evaluate(...)`,
`new RegExp(regex)`), while go routes the same calls through `evalHelper` and the
shared helpers (`query.go:487-499`). The drift was behavioural, not cosmetic:
`js.ElementR` parses its regex argument like a JavaScript literal
(`vendor/rod/lib/js/helper.go:40-44`), so `element_r("span", "/hello/i")` builds
`new RegExp("hello", "i")` in go, while the hand-written path handed the raw
string to `new RegExp(...)` and matched nothing.

- [x] Red-green: `spec/element_regex_query_parity_spec.cr` drives a live page and
      expects `/hello/i` and `/GOODBYE/i` to match case-insensitively, plain
      patterns to stay case sensitive, and the search to stay scoped to the
      receiver. The flag example answered `ElementNotFoundError` before the fix.
- [x] `src/rod/element.cr`: the five element-scoped queries now call
      `@page.eval_helper(Rod::JS::ELEMENT | ELEMENT_X | ELEMENT_R | ELEMENTS |
      ELEMENTS_X, ...)`, and `elements`/`elements_x` go through the element's own
      `elements_by_js` (go's `el.ElementsByJS` → `el.page.Context(el.ctx)`).
      `spec/element_spec.cr` now asserts the helper function is the first JS
      argument instead of a pinned script string.
- [x] Ledger: the five `query.go::method::Element.*` rows name the helper they
      run; `Element.ElementR` also points at the new live spec.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (693 examples, 0 failures), `make check-go-*` pass.

---

### Phase 46 — `Element#frame` keeps the page's panic handler ✅

go's `Element.Frame` clones the page by struct assignment (`clone := *el.page`,
`element.go:458-471`), then replaces only the frame id, the JS context id, the
element and the sleeper — so the iframe page keeps the page's panic function
(`e`). The port built a fresh `Page`, so `frame.must_*` raised without ever
calling the handler the page had installed (`must.go:34-40`).

- [x] Red-green: `spec/element_frame_panic_parity_spec.cr` installs a handler on
      the page, takes the frame of a stubbed iframe element and expects a failing
      `must_element` on the frame to reach that handler. It counted 0 calls
      before the fix and 1 after.
- [x] `src/rod/element.cr`: `Element#frame` copies `@page.e_handler` onto the
      clone. `src/rod/page.cr` gained the protected `e_handler` reader next to
      the writer `with_panic`/`set_panic_handler` already used.
- [x] Frame clone fields re-audited against go: frame id, element, element
      sleeper, page ctx and panic handler all match; a fresh JS context is kept
      (`element.go:466`). go's struct copy additionally shares the `helpers`
      cache, `sessionCancel` and the event hub — left as-is because no ported
      behaviour depends on the sharing; re-open if one does.
- [x] Ledger: `element.go::method::Element.Frame` records what the clone
      inherits.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (694 examples, 0 failures), `make check-go-*` pass.

---

### Phase 47 — `Element#parents` walks the receiver's ancestors again ✅

`Element#parents` was reported `ported` but did not work: it hand-wrote the walk
and ran it straight on the page (`@page.elements_by_js(opts)`) without binding
`this` to the element, so in real use `this` was the global object, the walk
never started and the method answered an empty list. go calls
`el.ElementsByJS(evalHelper(js.Parents, selector))` (`query.go:516-518`) with a
**required** selector. The stub-only spec hid it by asserting the recorded
options of the page stub.

- [x] Red-green: `spec/element_parents_parity_spec.cr` drives a live page with
      nested `div`s and expects `leaf.parents("div")` → `["middle", "outer"]`,
      selector filtering, and no self-report. All three answered `[]`/`0` before
      the fix.
- [x] `src/rod/element.cr`: `parents(selector : String)` is now required and runs
      `elements_by_js(@page.eval_helper(Rod::JS::PARENTS, selector))`, which binds
      `this` and goes through the page context like go. The non-go optional
      `selector : String?` overload is gone (`must_parents` already required it).
- [x] `spec/element_spec.cr`: the stubbed spec asserts the `parents` helper is the
      first JS argument instead of the old pinned script.
- [x] Ledger: `query.go::method::Element.Parents` records the helper path and why
      the old script answered `[]`.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (697 examples, 0 failures), `make check-go-*` pass.

---

### Phase 48 — `Element#get_xpath` evaluates on the element again ✅

`Element#get_xpath` ran its helper on the page (`@page.evaluate(opts)`), while go
evaluates it on the element (`el.Evaluate(evalHelper(js.GetXPath, optimized))`,
`element.go:747-754`) and `Element.Evaluate` binds `this` to the element's remote
object (`element.go:733-735`). With `this` unbound the helper took the document
branch, so **every element answered `/`** — another ported-but-broken path whose
only coverage was a stub asserting the recorded options.

- [x] Red-green: `spec/element_xpath_parity_spec.cr` drives a live page and
      expects `/html/body/div/span` and, optimized, `//*[@id='leaf']`, plus
      scoping when a same-tag sibling is appended. All three answered `/` before
      the fix.
- [x] `src/rod/element.cr`: `get_xpath` calls the element's `evaluate(opts)`
      (i.e. `@page.context(@ctx).evaluate(opts.this(@object))`) instead of
      `@page.evaluate(opts)`.
- [x] `spec/element_spec.cr`: the stub page overrides `context` to keep capturing
      and the spec now asserts the element's remote object is `this`, so the
      regression is caught without a browser too.
- [x] Swept the remaining `@page.evaluate`/`@page.eval_helper` call sites in
      `element.cr`: every other one already goes through the element's
      `evaluate`/`wait`, which bind `this`; `dev_helpers.cr`'s mouse tracer is
      page-scoped by design.
- [x] Ledger: `element.go::method::Element.GetXPath` records the element-scoped
      evaluation and why the page-level call failed.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (700 examples, 0 failures), `make check-go-*` pass.

---

### Phase 49 — one quad-geometry implementation ✅

Quad geometry existed twice: `Rod::Util::Quad` (used by `Element#interactable`,
`#hover`, `#move_mouse_out`, `#screenshot`) re-implemented the shoelace area,
vertex average, first-quad-with-area and bounding box that the generated
`Cdp::DOM` helpers already carry as the port of go's `DOMQuad` patch methods
(`lib/proto/a_patch.go:70-120`). Phase 30 had to fix the same bug in both copies
when they drifted.

- [x] Characterization first: `spec/quad_util_equivalence_spec.cr` pins the util
      module against the generated helpers over whole-number, sub-pixel,
      counter-clockwise, go-fixture, degenerate and sliver quads, plus the
      multi-quad box and "first quad with area >= 1" rules. It passed before the
      change — the two copies agree today — so this phase is a refactor plus a
      guard, not a bug fix (unlike Phases 47/48).
- [x] `src/rod/util/quad.cr` now delegates `len`/`each`/`center`/`area`/
      `one_point_inside`/`box` to `::Cdp::DOM` (the `::` prefix is required:
      inside `Rod::Util`, bare `Cdp` does not resolve to the top-level module) and
      only adapts the result types to `Rod::Point`/tuples.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (704 examples, 0 failures), `make check-go-*` pass.

---

### Phase 50 — generation no-op gate ✅

`docs/generation.md` claims a regeneration of the pinned vintage is byte-for-byte
reproducible, but nothing enforced it: the claim was last checked by hand, and
Phase 30 had to edit a template *and* its generated file together.

- [x] Verified the claim: `make generate-crystal CDP_CHROMIUM=160.0.8168.1
      CDP_V8=16.0.61` on a clean tree leaves `git status --short src/cdp` empty
      (all 154 generated `.cr` files reproduce exactly).
- [x] `scripts/check_generate_crystal.sh` + `make check-generate-crystal`:
      regenerate the pinned vintage into `temp/cdp_generated/`, format it like
      `make generate-crystal` does, and `diff -r` it against `src/cdp` (ignoring
      `._*`/`.DS_Store` sidecars). Red-green: a planted hand edit in
      `src/cdp/cdp.cr` failed the gate naming that file; the clean tree passes.
- [x] `docs/generation.md` documents the gate and its network requirement.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (704 examples, 0 failures), `make check-go-*` pass.

### Phase 51 — `ScrollIntoView` waits for the root repaint ✅

The `query.go` lead (candidate e) came back clean, but the element it returns for
an iframe hit is a JS-context clone, and that clone exposed two older drifts:

- `Element#scroll_into_view` was defined **twice** in `src/rod/element.cr`. The
  later, JS-only definition (`this.scrollIntoView({behavior: 'instant', ...})`)
  silently replaced the faithful one, so go's repaint wait, the
  `DOM.scrollIntoViewIfNeeded` call and the trace/slow-motion hooks never ran.
  The existing `#scroll_into_view` spec passed vacuously because its stub element
  overrode the string `evaluate` overload the JS version used.
- `Page#wait_repaint` evaluated the `requestAnimationFrame` promise on the frame
  itself. go evaluates it on `p.root` with the comment "iframe doesn't trigger
  requestAnimationFrame" (`page.go:849-853`), and the port re-derived the root by
  walking `@element` — which answers the page itself for a JS-context clone, so
  `WaitStableRAF` on an element found by `Page#search` inside an iframe blocked
  forever on a throttled frame (measured: `setTimeout` resolved, `rAF` did not).

- [x] Red-green, live: the ported `TestSearchIframes`/`TestSearchIframesAfterReload`
      and `TestIframes` examples hung (>2 min, aborted) once `ScrollIntoView`
      waited for a repaint; they pass in 0.8 s / 0.4 s now.
- [x] Red-green, unit: `spec/element_spec.cr` asserts the CDP sequence
      (`DOM.getContentQuads` then `DOM.scrollIntoViewIfNeeded` with the element
      object id) — the vacuous version let the JS scroll through its stub.
- [x] `spec/element_spec.cr` `#focus/#blur`: both run as user gestures
      (`EvalOptions#user_gesture?`), like go's `Eval(...).ByUser()`.
- [x] `spec/page_misc_parity_spec.cr`: `wait_repaint` evaluates on the root page,
      and `root_page` survives `context`/`dup` clones.
- [x] `src/rod/page.cr`: `Page#root` follows go — set to the page itself in
      `Browser#page_from_target`/`#page_from_session`, inherited by
      `Element#frame` and by every `dup`/`context` clone; `root_page` reads it.
      `src/rod/dev_helpers.cr` had a private `root_page` walking only one level;
      it is gone, so trace overlays draw on the real root
      (`dev_helpers.go:114-124`).
- [x] `src/rod/element.cr`: duplicate `scroll_into_view` removed, the remaining
      one waits `wait_stable_raf` then calls `DOM.scrollIntoViewIfNeeded`;
      `focus`/`blur` pass `user_gesture: true`.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (708 examples, 0 failures), `make check-go-*` pass.

---

### Phase 52 — dev-helper trace overlays are drawn and removed ✅

Auditing `dev_helpers.go` (candidate h) showed `ExposeHelpers` matches go but the
trace overlays did not: `Page#overlay` and `Element#overlay` returned an empty
proc ("avoid teardown eval"), and `try_trace_req` never drew its overlay at all.
go returns a remove function that evaluates `js.RemoveOverlay` with the same id
(`dev_helpers.go:114-131`, `198-211`) and its tracer goroutine removes the
wait-requests overlay when the page context ends (`dev_helpers.go:157-195`), so
the port leaked one overlay div per traced operation, plus `elementOverlay`'s
100 ms reposition timer (which keeps firing against the stale div).

- [x] Red-green: `spec/dev_helpers_parity_spec.cr` asserts the draw and remove
      evals for `Page#overlay` (on `root_page`), `Element#overlay` (on the
      element) and `try_trace_req` (draw for includes/excludes, remove after the
      page context is cancelled). All three failed before the fix: the remove
      evals did not exist and `try_trace_req` drew nothing.
- [x] `src/rod/dev_helpers.cr`: both overlays now return `-> { remove_overlay(id) }`,
      a best-effort `js.removeOverlay` eval like go's `_, _ =`; `try_trace_req`
      draws with the includes/excludes payload and its fiber selects on
      `@ctx.done.receive?` (a closed channel is immediately ready in Go but
      raises in Crystal) to remove it.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (711 examples, 0 failures), `make check-go-*` pass.

---

### Phase 53 — `Page#expose` listens for its binding ✅

Candidate (g) (`page_eval.go`) is mostly equal, but its ledger row for
`TestPageExpose` cited only stub specs of the *error* paths. Porting the upstream
*live* test found a broken feature: `expose` builds `each_event`'s **wait**
function and only called it inside `stop`, so nothing listened for
`Runtime.bindingCalled`. Calling an exposed function hung until the context
deadline (the JS promise never resolved) and `stop` blocked forever in the
listener loop. go starts it with `go p.EachEvent(...)` (`page_eval.go:214`).

- [x] Red-green, live: `spec/live_browser_parity_spec.cr` ports `TestPageExpose`
      — expose a function, call it twice concurrently after a reload, then
      `stop()` (a second `stop()` must fail) and reload so the function is
      unbound. It hung (>3 min, aborted) before the fix and passes in ~0.6 s now.
- [x] Red-green, stub: `spec/page_eval_parity_spec.cr` asserts `must_expose`
      exists with expose's function shape. It did not compile before the fix:
      `must_expose` declared `Proc(JSON::Any, JSON::Any)` but handed it to
      `expose`, and `Rod::Page`'s `method_missing` reported the overload mismatch
      as `undefined method 'must_expose'`.
- [x] `src/rod/page.cr`: the listener runs in a fiber on the expose context and
      is torn down by cancelling that context; `stop` follows go's order (remove
      the new-document script, `Runtime.removeBinding`, then `cancel`); the
      callback eval runs on the expose context like go's `p.Evaluate`; `expose`
      accepts a nil function like go's `Expose(name, nil)`.
- [x] `src/rod/must.cr`: `must_expose` takes expose's tuple-returning proc and a
      nilable one, wrapping `stop` errors through the panic hook like go's
      `p.e(s())` (`must.go:479-484`).
- [x] Spec hygiene: `make test` runs `crystal spec spec` with
      `CRYSTAL_CACHE_DIR` pinned to the git-ignored `.crystal-cache/`, so a
      concurrent run from another checkout cannot make this repo execute that
      checkout's example list (it happened once: `../dataframe/spec/...`).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (715 examples, 0 failures), `make check-go-*` pass.

---

### Phase 54 — `ScrollScreenshot` capture flags match go's `omitempty` ✅

The Phase 53 gate run failed `TestScrollScreenshot` with
`-32000 Unable to capture screenshot`, deterministically (HEAD failed too, so it
was not the change under test). go's own `TestScrollScreenshot` passed on the
same machine, so the requests differed: the port sent `"fromSurface": false`
with a `clip`, and go does not — its proto field is
`FromSurface bool` with `json:"fromSurface,omitempty"`
(`vendor/rod/lib/proto/page.go:1745-1746`), so the `FromSurface: false` literal in
`ScrollScreenshot` is dropped and CDP keeps its documented default (`true`).
Chrome rejects `fromSurface: false` for clipped captures.

- [x] Red-green: `spec/screenshot_spec.cr` captures the `Page.captureScreenshot`
      payload and asserts `fromSurface`/`captureBeyondViewport`/`optimizeForSpeed`
      are absent (the first two failed before the fix); the live
      `TestScrollScreenshot` example went from a deterministic
      `-32000 Unable to capture screenshot` to passing in ~6 s.
- [x] `src/rod/page.cr`: the scroll loop builds the request with format, quality
      and clip only, exactly what go puts on the wire.
- [x] The same commit pins `CRYSTAL_CACHE_DIR` to the git-ignored
      `.crystal-cache/` and runs `make test` as `crystal spec spec`, so a
      concurrent run from another checkout cannot make this repo execute that
      checkout's examples (it did once: `../dataframe/spec/...`).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (715 examples, 0 failures), `make check-go-*` pass.

---

### Phase 55 — Eval requests omit false flags like go's `omitempty` ✅

Same class as Phase 54, one request further: go's `RuntimeCallFunctionOn` fields
are `bool` with `json:",omitempty"` (`vendor/rod/lib/proto/runtime.go`), so
`ReturnByValue: false` / `AwaitPromise: false` / `UserGesture: false` never reach
the wire. `Page#evaluate_internal` mapped `EvalOptions`' plain `Bool`s straight
into the `Bool?` proto fields, so the port always sent all three — including in
the helper-registration requests, where go sends nothing.

- [x] Red-green `spec/eval_request_payload_parity_spec.cr` (new): captures the
      `Runtime.callFunctionOn` payload from `Page#evaluate` and asserts the three
      false flags are absent while `returnByValue: true` is present (red: all
      three present as `false`), plus the inverse case (all three `true` when the
      options ask for them; red: `returnByValue` present as `false`).
- [x] `src/rod/page.cr`: `evaluate_internal` passes `nil` for false options, and
      the three helper-building requests (`() => window`, `functions`, per-helper
      factory) stop sending explicit `false`.
- [x] This closes the last CDP-default lead from Phase 54: only four proto fields
      document "Defaults to true", and `src/rod` constructs none of them with an
      explicit `false` (verified: `fromSurface` was the only one, fixed in 54).
      Phase 55 also closed the `browser.go` lead (`Page`/`Pages` close-on-error
      and ordering match) and the devices table (`lib/devices/list.go`, all 36
      entries byte-equal to `src/rod/util/devices.cr`).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (717 examples, 0 failures), `make check-go-*` pass.

---

### Phase 56 — Element operations run in the element's context ✅

go-rod re-contexts the page for element operations:
`el.page.Context(el.ctx)` appears **15 times** in `element.go` (lines 88-734) —
`Mouse.MoveTo`/`Click`, `Touch.Tap`, `Keyboard.Type`, `KeyActions`, `InsertText`,
`ElementFromPoint`, `ElementFromObject`, `WaitRepaint`, `Wait`, `GetResource` ×2,
`Screenshot`, `Release`, `Evaluate`. The port already re-contexted 7 of them
(interactable's `element_from_point`, `wait`, `wait_repaint`, `resource`,
`background_image`, `release`, `element_from_object`), but **8 still went straight
to `@page`**: `click`, `hover`, `tap`, `type`, `key_actions`, `input`'s
`insert_text`, `screenshot` and `evaluate`. An element cloned by
`Element#timeout`/`Element#context` therefore ignored its own deadline for every
input action, screenshot and JS evaluation.

- [x] Red-green `spec/element_context_parity_spec.cr` (new): a recording page
      stub plus a spy mouse/keyboard/touch, and an element stub with
      `scroll_into_view`/`wait_*`/`shape` faked, asserts every one of the eight
      paths runs with the *element's* context (six examples: evaluate, click +
      hover, type + key actions, tap, input, screenshot). All six failed before
      the fix; the screenshot case drives a cancelled element context and
      expects `ContextCanceledError`.
- [x] `src/rod/element.cr`: the eight call sites now use `@page.context(@ctx)`,
      matching go's pattern. `move_mouse_out` deliberately stays on `@page` —
      go's `MoveMouseOut` is the one site that does *not* re-context
      (`element.go:656-664`).
- [x] `spec/element_spec.cr`: `ScreenshotStubPage` records its calls through a
      shared array, because `Page#context(ctx)` dups the page and an `Int32`
      counter would be lost on the clone.
- [x] Note on the cached input objects: go's `Page.Mouse`/`Keyboard`/`Touch` are
      lazily created (`newMouse()`), so a cloned page that has not built them yet
      binds them to the clone — the port's `@mouse ||=` behaves identically.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (723 examples, 0 failures), `make check-go-*` pass.

---

### Phase 57 — Event waits restore domains through `EnableDomain` ✅

go's `eachEvent` enables the callback's domains through `Browser.EnableDomain`
(`browser.go:364-371`), which consults the state registry (`states.go:60-73`): if
the domain is already enabled it sends nothing, and its restore function is a
no-op. The port called `*.enable`/`*.disable` directly, so a wait that ended
**disabled a domain someone else had enabled** — e.g. `page.enable_domain(Network)`
followed by `wait_request_idle` left `Network` off, silently killing network
events for every later wait.

- [x] Red-green `spec/each_event_domain_parity_spec.cr` (new):
      `Browser#enable_domain(Network)` (restore still held) then an `each_event`
      wait on `Network` events with an already-cancelled context, so its restores
      run inside the example. Red before the fix:
      `["Network.enable", "Network.disable"]` recorded; green now: neither. A
      second example pins the normal path (nobody else enabled it → both calls
      happen).
- [x] `src/rod/browser.cr`: new `Browser#enable_domain_by_name(session_id,
      method_name, params)` holds the state-aware enable/restore logic and
      `#enable_domain` delegates to it. `each_event` uses it, and
      `wait_event_typed` drops its own copy of the same logic (Phase 35 had fixed
      `WaitEvent` inline; both now share one primitive).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (725 examples, 0 failures), `make check-go-*` pass.

---

### Phase 58 — Page domain enablement goes through `EnableDomain` ✅

Two more sites of the Phase 57 class, both in `page.go`:

- `Page.SetExtraHeaders` returns `p.EnableDomain(&proto.NetworkEnable{})` as its
  cleanup (`page.go:139-147`).
- `Page.HandleDialog` keeps the restore from `p.EnableDomain(&proto.PageEnable{})`
  and calls it when the dialog is handled (`page.go:613-631`).

The port called `Network.enable`/`Network.disable` and `Page.enable`/`Page.disable`
unconditionally, so both turned the domain off for whoever had enabled it before
(e.g. `page.enable_domain(Network)` followed by `set_extra_headers` killed network
events, and a dialog handled while someone held the Page domain disabled it).

- [x] Red-green `spec/page_extra_headers_domain_parity_spec.cr` (new): a
      recording client shows `["Network.enable", "Network.setExtraHTTPHeaders",
      "Network.disable"]` before the fix and only
      `Network.setExtraHTTPHeaders` after it when the domain was already on;
      `["Page.enable", "Page.handleJavaScriptDialog", "Page.disable"]` versus
      only `Page.handleJavaScriptDialog` for `handle_dialog`. Two companion
      examples pin the normal path (nobody else enabled it → enable and disable).
- [x] `src/rod/page.cr`: both methods use `Page#enable_domain` (which is
      `browser.context(@ctx).enable_domain(@session_id, ...)`, like
      `Page.EnableDomain` in `states.go:108-110`) and return/call its restore.
- [x] `spec/page_wait_parity_spec.cr`: `DialogStubBrowser` records through the
      page's list, because the enable now goes through the browser (as in go).
      `HijackRouter#stop` is *not* in this class — go's `Stop` calls
      `FetchDisable` unconditionally (`hijack.go:189-192`), so the port matches.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (729 examples, 0 failures), `make check-go-*` pass.

---
