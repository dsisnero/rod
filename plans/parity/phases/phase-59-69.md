# Phases 59–69 (Archived Snapshot)

> **Status: archived snapshot — completed.** This page preserves evidence for phases 59–69 (input helpers, element context, snapshot flags, wait/trace/stream fixes, page creation options).
> No open items: all phases below are done. Current work and next steps live in
> [plans/parity.md](../../parity.md).

### Phase 69 — `Browser#page` accepts go's `Target.createTarget` options ✅

go's entry point is `func (b *Browser) Page(opts proto.TargetCreateTarget)`
(`browser.go:267-316`): it forwards the caller's options, forces the creation URL
to `about:blank`, pins the browser context, then navigates when `opts.URL` is
non-empty. The port only had `page(url : String)`, which built a
`Target.createTarget` request with **every option nil**, so go-rod's
`Page(proto.TargetCreateTarget{NewWindow: true})` — open a new window instead of a
tab — had no equivalent: users had to drop to raw CDP and hand-build the target
and page.

- [x] Red-green `spec/browser_page_creation_parity_spec.cr`: the new overload is
      driven against `PageCreationBrowser`, asserting the wire payload
      (`url: "about:blank"`, `newWindow: true`, `background: true`,
      `browserContextId`) and that a non-empty URL navigates afterwards — for
      `about:blank` too, since go only skips an *empty* URL. Red as an API gap
      (`undefined method 'page' for PageCreationBrowser`), green after.
- [x] `src/rod/browser.cr`: `page(opts : Cdp::Target::CreateTarget)` plus a private
      `create_page` shared with the string overload (which keeps its documented
      convenience semantics: `page()`/`page("about:blank")` do not re-navigate,
      pinned by the existing example).
- [x] Live `spec/browser_page_creation_parity_spec.cr` example:
      `browser.page(CreateTarget.new("", new_window: true))` opens a usable page
      at `about:blank` on real Chrome.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (757 examples, 0 failures), `make check-go-*` pass.

---

### Phase 68 — `StreamReader` surfaces close errors and never truncates a chunk ✅

go's `StreamReader.Close` is `return proto.IOClose{...}.Call(sr.c)` (`utils.go:178-181`)
and `TestPagePDF` asserts `g.Nil(s.Close())`; the port wrapped the call in a bare
`rescue` and returned success for a failed close. The same class as Phase 67
found with the `rescue` sweep.

Its `Read` also checked `@eof` **before** serving the buffered chunk, so a chunk
that arrived together with `eof: true` lost its tail when the caller's slice was
smaller than the chunk.

- [x] Red-green `spec/screenshot_spec.cr`: a `FakeStreamClient` close failure must
      raise `IO::Error` and leave the handle usable (red: nothing raised), and a
      `{data: "abcdef", eof: true}` chunk read through a 3-byte slice must yield
      `abc`, `def`, then `0` (red: `abc`, then `0`).
- [x] `src/rod/util/utils.cr`: `close` raises `IO::Error` on a CDP failure, marks
      the handle closed only after success (so a retry works) and stays idempotent
      after success; `read` serves buffered data before honouring `@eof`.
- [x] `src/rod/must.cr`: `must_pdf` closes the reader but ignores a close failure,
      because go's `MustPDF` never closes at all (`must.go:407-415`) — a close
      error must not fail a document that was already read.
- [x] Divergences documented (structural section + ledger): no public `Offset`
      field (constructor argument, advanced per chunk), and an `eof` chunk keeps
      its data instead of being dropped as in go. Chrome's `IO.read` never
      reports `eof` with data today, so both are defensive.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (754 examples, 0 failures), `make check-go-*` pass. (One full-suite run
      errored in the live hijack example under load; it passes in isolation and
      on the re-run — recorded in the Gotchas.)

---

### Phase 67 — `Element#interactable` surfaces go's covered-check error ✅

go's `Interactable` (`element.go:378-408`) ends with

```go
isParent, err := el.ContainsElement(elAtPoint)
if err != nil { return }
if !isParent { err = &CoveredError{elAtPoint} }
```

so a failing coverage check stops the caller. The port special-cased one message:

```crystal
covered = begin !contains_element(el_at_point)
          rescue ex
            msg.includes?("same JavaScript world") ? false : raise ex
          end
```

which turned a real CDP failure into "not covered" — i.e. `interactable`
**returned a click point it could not verify**, and `wait_interactable` (which
only retries `CoveredError`) accepted it. That message is what Chrome answers
when a `callFunctionOn` mixes objects from two JS worlds, which is exactly the
bug Phases 62/63 fixed (element requests now carry the element's context and a
refreshed iframe element is built on the parent page), so the band-aid outlived
its cause.

- [x] Red-green `spec/element_spec.cr`: `InteractableStubElement` gained a
      `contains_error`; the new example asserts `interactable` re-raises the
      cross-world error. Red before (no raise — it returned the point), green
      after.
- [x] `src/rod/element.cr`: the covered-check is
      `raise CoveredError.new(el_at_point) unless contains_element(el_at_point)`,
      with only go's `ErrNodeNotFoundAtPos` → `InvisibleShapeError` translation
      kept around it.
- [x] Verified the rescue is no longer needed: `spec/live_browser_parity_spec.cr`
      (59 examples: click/hover/tap/iframe/interactable), the interactable
      parity spec and the iframe reload spec all pass without it.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (752 examples, 0 failures), `make check-go-*` pass.

---

### Phase 66 — `Element#wait_stable` races its tick with the element context ✅

go's `Element.WaitStable` (`element.go:519-550`) waits for `WaitVisible()` first,
defers the `stable` span only after that succeeded, and then `select`s between a
`time.NewTicker(d)` and `el.ctx.Done()`. The port traced `stable` *before*
`wait_visible` (so a failing visible wait still produced a span, in the wrong
order) and slept with a plain `sleep(duration)`, checking `@ctx.cancelled?` only
on the next iteration: an element cloned with `#timeout`/`#context` kept sleeping
after its deadline. `WaitStableRAF` had the same span-placement difference.

- [x] Red-green `spec/element_wait_stable_parity_spec.cr` (new): a stub element
      whose `wait` raises proves the `visible` span is logged and the
      `stable`/`stable RAF` span is not (red: `[wait] stable` came first), and a
      `with_cancel` clone whose tick is `5.seconds` must abort on a cancel issued
      after 50 ms (red: it took 5.003 s, green: ~50 ms).
- [x] `src/rod/element.cr`: `wait_visible` runs before the trace in both methods,
      and `wait_stable` uses `select` between `@ctx.done.receive?` and
      `timeout(duration)`, raising `@ctx.err` exactly like go's `el.ctx.Err()`.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (751 examples, 0 failures), `make check-go-*` pass.

---

### Phase 65 — Page wait helpers emit go's trace spans ✅

`Browser#trace(true)` makes go-rod log a span per operation through
`p.tryTrace(typ, msg...)` (`dev_helpers.go:133-144`), and users read those lines
(or the generated overlays) to see what a script is waiting on. The port had the
tracer but only wired the element and input sites; the page-level waits were
silent, and one element site traced where go does not:

| go site | span | port before |
|---|---|---|
| `Page.WaitOpen` (`page.go:661-665`) | `wait open`, inside the returned closure | none |
| `Page.WaitEvent` (`page.go:688-691`) | `event <protoEvent>` | none |
| `Page.WaitNavigation` (`page.go:702-705`) | `navigation <name>`, inside the closure | none |
| `Page.WaitRequestIdle` (`page.go:718`) | `request-idle` | none |
| `Page.WaitDOMStable` (`page.go:784`) | `dom-stable` (whole body) | none |
| `Page.WaitStable` (`page.go:822`) | `stable` (whole body) | none |
| `Element.Wait` (`element.go:608-610`) | *no span* | traced `opts.to_s` |

The port now matches all 31 upstream trace sites: 17 in `element.cr`, 2 in
`keyboard.cr`, 1 in `mouse.cr`, 1 in `touch.cr`, and 10 in `page.cr` (8
`tryTrace` + `tryTraceQuery` + `tryTraceReq`).

- [x] Red-green `spec/dev_helpers_parity_spec.cr`: a recording
      `Rod::Util::Utils::Log` captures the span lines (the tracer prefers the
      trace logger). Two examples assert the six new spans — including that
      `wait_open`/`wait_navigation` log when the *returned wait* runs and
      `wait_dom_stable`/`wait_stable` log at helper entry — and one asserts a
      bare `Element#wait` stays out of the log while `wait_visible` logs once.
      Red before: no lines, plus a stray `[wait] () => true()` from
      `Element#wait`.
- [x] `src/rod/page.cr`: spans follow go's `defer` placement — entry for
      `wait_event`/`wait_request_idle`/`wait_dom_stable`/`wait_stable`, inside
      the returned closure for `wait_open`/`wait_navigation`.
- [x] `src/rod/element.cr`: `Element#wait` no longer traces; the `Wait*`
      wrappers keep their own spans.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (748 examples, 0 failures), `make check-go-*` pass.

---

### Phase 64 — `Element#screenshot` sends the quality go always transmits ✅

`Element.Screenshot` builds `&proto.PageCaptureScreenshot{Quality: gson.Int(quality),
Format: format}` (`element.go:676-707`). `gson.Int` returns a non-nil `*int`
(`gson/read.go:249-251`), so the `json:"quality,omitempty"` tag never drops it:
Chrome always receives `quality`, including `0`. The port sent
`quality == 0 ? nil : quality`, so the default capture omitted the field, and it
passed `format` straight through, so an empty format reached Chrome as
`"format":""` (go omits it through `omitempty` and Chrome keeps its `png`
default — the port's payload is rejected instead).

Found with the `gson.Int(0)` class-sweep recipe; the other nine `gson.Int` sites
(`Describe` depth, the four mouse `Buttons`, `MaxTouchPoints`, `Key.Encode`
location, `MustSetWindow` bounds) already matched.

- [x] Red-green `spec/element_spec.cr`: `ScreenshotStubPage` now records the
      `PageCaptureScreenshot` it is handed, and two examples assert the payload —
      defaults produce `quality: 0` + `format: png`, an explicit `(jpeg, 80)`
      produces `quality: 80`, and `("", 0)` omits the format. Red before:
      `quality` was `nil` and `format` was `""`.
- [x] `src/rod/element.cr`: `opts.format = format.empty? ? nil : format`,
      `opts.quality = quality.to_i64`.
- [x] `spec/live_browser_parity_spec.cr`: live `TestElementScreenshot` coverage —
      `Element#must_screenshot` (png, quality 0) parses as a PNG of the element's
      box, and `screenshot(jpeg, 0)` returns a JPEG of the same width, so Chrome
      accepting the always-present quality is proven against a real browser.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (745 examples, 0 failures), `make check-go-*` pass.

---

### Phase 63 — The iframe element refresh keeps the parent page's JS context ✅

`refresh_iframe_element` (Crystal-internal, `page.cr:2224-2249`) re-finds the
`<iframe>` node after Chrome answers a stale-node error while an iframe page
resolves its JS context. It built the replacement with
`Element.new(object, self, @ctx, @sleeper)`, i.e. on the *iframe* page.

go keeps an iframe's backing element on the **parent** page: `Element.Frame`
copies `el.page` and assigns `clone.element = el` (`element.go:458-471`), and
every object-based element is created by `ElementFromObject`, which resolves the
object's JS context on the page that builds it (`page.go:928-954`). Building it
on the iframe page means `ensure_js_helper` creates `functions` in the content
document's JS world while the element's object handle belongs to the parent
document — the helper object and the `this` object end up in different worlds.

- [x] Red-green `spec/page_iframe_element_refresh_parity_spec.cr` (new): a stub
      browser answers the first `DOM.describeNode` (objectId `iframe-el`) with
      go's stale-node phrasing, then serves the refresh (`DOM.getDocument`,
      `DOM.querySelectorAll`, `DOM.resolveNode`) and the retried content-document
      resolution. Red before: `page.element` was the iframe page, and no
      `Runtime.evaluate` (the parent's `window` probe from
      `ElementFromObject`) appeared in the traffic. Green after: the refreshed
      element is owned by the parent page and keeps object id
      `refreshed-iframe`, and the eval still resolves the iframe's own context
      (`iframe-window`).
- [x] `src/rod/page.cr`: `refresh_iframe_element` builds the candidate with
      `owner.element_from_object(resolved.object)` where `owner` is
      `@element.try(&.page)` (the parent page) with a `self` fallback; the DOM
      queries keep running on the page whose node went stale.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (742 examples, 0 failures), `make check-go-*` pass.

---

### Phase 62 — Element CDP requests run in the element's context ✅

Phase 56 fixed the 15 explicit `el.page.Context(el.ctx)` sites in `element.go`,
but go-rod has a second, implicit path: `proto.X{...}.Call(el)` passes the element
as the CDP client, and `proto.call` takes the context from
`Element.GetContext()` and the session from `Element.GetSessionID()`
(`lib/proto/a_interface.go:50-57`, `context.go:104-106`, `element.go:40-42`).
Every element request therefore honours an `Element#timeout`/`#context` clone.

The port called five of those with `@page`, so a cloned element's deadline never
applied:

| method | go (`vendor/rod/element.go`) | port before |
|---|---|---|
| `Describe` | `DOMDescribeNode{...}.Call(el)` (`425-434`) | `req.call(@page)` |
| `Shape` | `DOMGetContentQuads{...}.Call(el)` (`201-203`) | `.call(@page)` |
| `ScrollIntoView` | `DOMScrollIntoViewIfNeeded{...}.Call(el)` (`77`) | `.call(@page)` |
| `SetFiles` | `DOMSetFileInputFiles{...}.Call(el)` (`410-420`) | `.call(@page)` |
| `ShadowRoot` node | `DOMResolveNode{...}.Call(el)` (`448-451`) | `.call(@page)` |

The shadow root had a second bug: go builds it with
`el.page.Context(el.ctx).ElementFromObject(shadowNode.Object)` (`element.go:456`),
while the port used `Element.new(object, @page, @page.ctx, ...)`. That also
corrects the Phase 32 checklist claim that `Element#shadow_root` inherits the
*page's* ctx.

- [x] Red-green `spec/element_shadow_root_parity_spec.cr` (new, live): the shadow
      root answers queries while the element's context is live and stops after
      `cancel` (red before: the clone carried the page ctx). A second example
      cancels an element's context and asserts `describe`, `shape` and
      `set_files` raise `ContextCanceledError` (red before: `describe` answered
      normally); both first prove the same calls succeed on a live context.
- [x] `src/rod/element.cr`: `Element < ::Cdp::Client` (like go's `proto.Client`
      implementation, matching `Browser`/`Page`), so `.call(self)` carries
      `#context` and `#session_id`; the five sites above now pass the element.
      `describe` keeps returning `req.call(self).node`.
- [x] `spec/element_spec.cr`: the `#shadow_root` example drives a cancelled
      element context and asserts `shadow.ctx` is the receiver's context.
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (741 examples, 0 failures), `make check-go-*` pass.

---

### Phase 61 — Every `lib/js` helper call site reuses the shared definition ✅

`element.go` evaluates the shared helpers through `evalHelper(js.X)`, which
registers the definition plus its dependencies (`functions.inputEvent`) and runs
it with the element bound as `this`. `Element#input` was fixed in Phase 59; three
sites still hand-copied the JavaScript, and one of them dropped a flag:

- `Element.InputTime` → `el.Evaluate(evalHelper(js.InputTime, t.UnixNano()/1e6).ByUser())`
  (`element.go:294-304`). The port hand-wrote an equivalent arrow function
  **without `.by_user`**, so entering a time ran outside a user gesture.
- `Element.InputColor` → `el.Evaluate(evalHelper(js.InputColor, color))`
  (`element.go:315-327`).
- `Element.ContainsElement` → `el.Evaluate(evalHelper(js.ContainsElement, target.Object))`
  (`element.go:473-480`); the port hand-wrote the same loop.

With these three, all 33 helpers in `src/rod/util/js.cr` are either used directly
or exist only as a dependency, so the helper layer is fully wired
(`CONTAINS_ELEMENT`, `INPUT_TIME`, `INPUT_COLOR` were the last unused ones).

- [x] Red-green `spec/element_input_parity_spec.cr`: three new stub examples
      assert the recorded `EvalOptions` — the helper name (`inputTime`,
      `inputColor`, `containsElement`), the argument (`t.to_unix_ms`, the color,
      the target's `RemoteObject`), and the gesture flag (only `inputTime` is a
      user gesture, matching go). Red before the fix (`js_args.first` was a
      hand-written JS string / remote object).
- [x] `spec/element_spec.cr`: the `#input_time`, `#input_color` and
      `#contains_element` examples now assert the recorded helper call instead of
      matching the hand-written JavaScript text (the Phase 59 treatment), which
      also stops them passing when the helper call silently misbehaves. Added
      `HelperEvalStubElement` to record `evaluate(opts)`.
- [x] `spec/element_input_parity_spec.cr`: live example on a documented page —
      `input_time` on `<input type="date">` sets `value` to `2024-01-02`,
      `input_color` sets `#ff0000`, and `contains_element` answers
      true/true/false for kid/self/parent. This is what proves the helper
      dependency graph (`functions.inputEvent`) and the `this` binding work on a
      real page, not just against a stub.
- [x] Gates: `make format`, `make lint`, full `make test`, `make check-go-*`.

---

### Phase 60 — `CaptureDOMSnapshot` sends go's include flags and enables the domain ✅

`Page.CaptureDOMSnapshot` first calls `proto.DOMSnapshotEnable{}.Call(p)` and
discards the error (`_ =`, `page.go:601`), then asks for every optional table:
`includePaintOrder`, `includeDOMRects`, `includeBlendedBackgroundColors` and
`includeTextColorOpacities` are all `true` (`page.go:603-609`). The port called
`DOMSnapshot.captureSnapshot` alone and passed `nil` for all four, so every
optional table came back absent: no `paintOrders`, no
`offsetRects`/`scrollRects`/`clientRects`, no `blendedBackgroundColors`, no
`textColorOpacities`. Nothing caught it because the only coverage was a stub.

`TestPageCaptureDOMSnapshot` (`page_test.go:511-523`) was marked `ported` against
stub examples, and its upstream assertion is a *kind* check, not a value check:
`g.Is(domSnapshot.Strings, []string{})` compares `reflect.Kind` only
(`got/assertions.go:292-318`), so it passes for any slice — which is how a stub
could stand in for it. This is the "stub-only upstream test hides a broken path"
trap again (Phases 43/47/51/52).

- [x] Red-green `spec/page_dom_snapshot_parity_spec.cr` (new, live): ports the
      upstream test onto `fixtures/click.html` and asserts the layout data go
      asks for (`paint_orders.size == bounds.size`, the three rect tables,
      blended colors, text opacities). Red before the fix
      (`offset_rects` nil), green after. The second example keeps go's timeout
      half (1 s timeout clone, `utils.Sleep(1)`, `DeadlineExceeded`), which the
      port raises as `Rod::ContextTimeoutError`.
- [x] `spec/page_settings_parity_spec.cr`: payload round-trip examples — the
      stub records `DOMSnapshot.enable` before `DOMSnapshot.captureSnapshot`, the
      four include flags are `true` on the wire, and an `enable` failure is
      discarded like go's `_ =`.
- [x] `src/rod/page.cr`: `capture_dom_snapshot` enables the domain in a
      `begin/rescue` (go discards the error) and passes the four flags as `true`
      — `nil` would omit them, because the generated `Bool?` fields are
      `emit_null: false` (Phase 55's rule, applied to `include*` flags).
- [x] Divergence noted: `dom_diff_ratio` returns `0.0` when the current string
      table is empty, where go computes `1 - 0/0` (`NaN`, `page.go:810`) and
      never satisfies `df <= diff`. The guard avoids an unbounded
      `WaitDOMStable`; it only triggers on a page whose shared string table is
      empty, which a real document never produces.
- [x] Gates: `make format`, `make lint`, full `make test`, `make check-go-*`.

---

### Phase 59 — Input events use go's `js.InputEvent` helper as a user gesture ✅

`Element.Input` ends with `_, _ = el.Evaluate(evalHelper(js.InputEvent).ByUser())`
(`element.go:278`). The port hand-wrote the same two `dispatchEvent` calls inline
and *without* `.by_user`, so the `input`/`change` events were dispatched outside a
user gesture and the shared helper (byte-identical in `src/rod/util/js.cr` since
Phase 39) was never reused.

- [x] Red-green `spec/element_input_parity_spec.cr` (new): a page stub records the
      `EvalOptions` of the dispatch; red before the fix
      (`user_gesture? == false`, no `inputEvent` helper argument), green after.
- [x] `src/rod/element.cr`: the dispatch is
      `evaluate(@page.eval_helper(Rod::JS::INPUT_EVENT).by_user)`, still wrapped in
      the `rescue` that mirrors go's `_, _ =`.
- [x] `spec/element_spec.cr`: the two `#input` examples now assert the recorded
      dispatch options (helper name + user gesture) instead of matching the
      hand-written JavaScript text, which also stops them passing when the
      dispatch silently fails.
- [x] Ported upstream `TestSetDocumentContent` as
      `spec/page_document_content_parity_spec.cr`: it was already green (Chrome
      does the work), so it is a characterization guard for the document-swap
      path rather than a bug fix — recorded here so the next session does not
      mistake it for an untested area.
- [x] Closed the last Phase 2 bullet: `Page.cleanupStates` (see the Phase 2
      checklist) is a no-op upstream, so the ledger row is now
      `intentional_divergence` (inventory: 11 documented divergences).
- [x] Gates: `make format`, `make lint` (240 files), full `make test`
      (731 examples, 0 failures), `make check-go-*` pass.

---

---
