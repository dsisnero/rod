# Architecture

This repository ports `go-rod/rod` behavior to Crystal.

Core architecture:

- `src/rod/*`: high-level browser/page/element API surface
- `src/rod/util/*`: launcher, CDP transport, defaults, devices, utilities
- `src/cdp/*`: generated CDP protocol types
- `spec/*`: parity and behavior specs mapped from upstream Go tests
- `spec/support/*`: spec harness (pooled live browser, shared teardown helpers)

Upstream Go implementation under `vendor/rod` is the source of truth for
behavior.

## State that must stay shared

A page's JavaScript execution-context cache is shared between clones
(`Page::JsCtxCache`), because go-rod keeps `jsCtxID` behind a pointer "so that
page clones can share the change" (`vendor/rod/page.go:70`) and clears it on the
*root* page after a navigation (`page.go:188`). Anything that invalidates a
context must go through the shared holder, and callers that need an independent
cache (iframe pages, iframe-context elements) install a fresh one, mirroring
Go's `new(...)`.

## Element requests and contexts

go passes the element itself as the CDP client (`proto.X{...}.Call(el)`), and
`proto.call` takes the request context from `Element.GetContext()`
(`vendor/rod/lib/proto/a_interface.go:50-57`, `context.go:104-106`). Crystal's
`Rod::Element` is a `Cdp::Client` for exactly that reason: `#describe`, `#shape`,
`#scroll_into_view`, `#set_files` and `#shadow_root`'s node resolution therefore
honour an `Element#timeout`/`Element#context` clone.

Every JavaScript helper is injected through `@page.context(@ctx)` so `this` and
the `lib/js` helper object live in the same JS world; that is also why a refreshed
iframe element is rebuilt on the page that owns it (`element_from_object` on
`@element.page`) and why `Element#shadow_root` hands the receiver's context to
the returned element.

## Tracing and default logging

`Browser#trace(true)` logs a `[type] message page` span per operation, mirroring
go's `tryTrace`/`tryTraceQuery`/`tryTraceReq` sites (`vendor/rod/dev_helpers.go`).
Trace labels stay bracketed (`[wait]`, `[input]`, `[query]`, ...) because go's
`TraceType.String()` returns `[%s]` (`dev_helpers.go:26-28`).

Span placement follows the method go defers it in:

- `Element#click`/`#tap` trace only after their hover/enabled/interactable
  preconditions; `SelectText`/`SelectAllText`/`Select` focus before tracing and
  slow motion; `InputTime`/`InputColor` run focus/enabled/writable checks before
  tracing.
- `Element#set_files` formats paths as `[a b]` like go's `%v` and
  `Mouse#scroll` formats offsets with `%.2f` under the mouse lock
  (`input.go:288-321`).
- The `Element#wait_*` helpers trace after `wait_visible`, the page waits trace
  at helper entry, and `WaitOpen`/`WaitNavigation` trace inside the closure they
  return.

The default browser logger matches go's
`DefaultLogger = log.New(os.Stdout, "[rod] ", log.LstdFlags)` (`utils.go:67`):
`Rod::Util::Defaults::LoggerBackend` writes
`<YYYY/MM/DD> <HH:MM:SS> [rod] <message>` to stdout. A custom `Log.setup("rod",
...)` backend is preserved, and `browser.logger(...)` accepts either a Crystal
`Log` or a `Rod::Util::Utils::Log` callback.

`Browser#serve_monitor` serves the pages/screenshot monitor; `Page#overlay`,
`Page#expose_helpers` and the trace overlays use `lib/js` helpers through the
page context. When adding a traced operation, check where upstream puts the
`defer` and match its formatting instead of guessing.

## Public API details worth remembering

- `Browser#must_page` accepts go's variadic URL list and joins parts with `/`
  (`must.go:69-73`), so both `must_page("https://host", "path")` and
  `page!("https://host", "path")` target `https://host/path`.
- `Browser#page(opts : Cdp::Target::CreateTarget)` forwards every
  `Target.createTarget` option and the browser context; the target is created
  at `about:blank` and navigated afterwards when the URL is non-empty.

## Launcher and manager lifecycle

`Launcher#cleanup` waits for the browser to exit and removes its
`user-data-dir`; specs call it through `shutdown_launcher`
(`spec/spec_helper.cr`). `Rod::Util::Launcher::Manager` mirrors Go's
`Manager.launch`/`Manager.cleanup`: managed browsers are forced leakless, killed
on disconnect only when the caller asked for a managed browser, and their
profiles are always removed.
