# Rod Crystal

A Crystal port of [go-rod/rod](https://github.com/go-rod/rod), a high-level
browser automation library for the Chrome DevTools Protocol (CDP).

The goal is full parity with Go Rod while keeping Crystal idioms and best
practices. The Go source is vendored at `vendor/rod` (upstream `main` commit
`d38c753`, 2026-08-11) and is the source of truth for all behavior.

## What it does

Rod Crystal gives you a high-level API over CDP for browser automation and
scraping, plus access to the generated CDP types under `Cdp::*` when you need
low-level control. It mirrors the feature set of
[upstream Rod](https://github.com/go-rod/rod):

- **Chained context design** — timeout or cancel long-running operations through
  `Browser#timeout`, `Page#timeout`, `Element#timeout`, `#context`, and
  `#with_cancel` (including `Rod::Context` deadlines).
- **Auto-waiting** — `WaitVisible`, `WaitEnabled`, `WaitWritable`, `WaitStable`,
  `WaitStableRAF`, `WaitInteractable`, `WaitLoad`, `WaitRequestIdle`, and
  `WaitEvent` retry with the page/element sleeper instead of fixed sleeps.
- **Debugging friendly** — `Browser#trace(true)` logs operation spans, overlays
  highlights on the page, and `Browser#serve_monitor` exposes a local monitor for
  pages and screenshots. The default logger mirrors Go's `DefaultLogger`
  (`2026/11/23 04:34:41 [rod] <message>`).
- **Thread-safe state** — browser targets/states, input buttons/keys, and the
  pooled browser harness are synchronized for concurrent use.
- **Browser management** — `Rod::Util::Launcher` finds or downloads Chrome,
  launches managed/leakless browsers, and cleans up profiles; `Manager` keeps
  managed browsers leakless and cleans up on disconnect.
- **High-level helpers** — `Search`, `ElementsByJS`, `ElementByJS`,
  `HijackRequests` (request/response hijacking), `WaitDownload`, `WaitOpen`,
  `WaitNavigation`, `HandleDialog`/`HandleFileDialog`, `HandleAuth`, and
  `SetDocumentContent`.
- **Reliable events** — two-step `WaitEvent` / `EachEvent` subscriptions that
  keep caller-enabled CDP domains enabled, with no missed events while attaching.
- **Nested frames and shadow DOM** — iframe pages and `Element#shadow_root`
  preserve the owning JavaScript world and element context.
- **No leaked browsers** — leakless launcher mode and pooled live-browser specs
  remove browser processes and profiles after runs.
- **Full CDP bindings** — `src/cdp` is generated from the pinned Chromium/V8
  protocol definitions and kept in sync by the generation gate.

## Installation

Add this to your application's `shard.yml`:

```yaml
dependencies:
  rod:
    github: dsisnero/rod
```

Then run `shards install`.

## Usage

```crystal
require "rod"

# Connect to existing browser
browser = Rod::Browser.new
browser.connect("ws://localhost:9222/devtools/browser/...")

# Get page and navigate
page = browser.page
page.navigate("https://example.com")

# Find elements and interact
element = page.element("h1")
puts element.text

# Close browser
browser.close
```

### Must bang aliases

All `must_*` helpers also support `!` aliases:

```crystal
browser = Rod::Browser.new.connect!
page = browser.page!("https://example.com")
title = page.element!("h1").text!
```

`page!` is an alias for `must_page`, `element!` for `must_element`, etc.
Like Go's `Browser.MustPage(url ...string)`, `must_page`/`page!` accept
variadic URL parts and join them with `/`:
`browser.must_page("https://example.com", "path")` targets
`https://example.com/path`.

### Opening pages

`page` creates a tab. Pass a `Target.createTarget` request for everything
go-rod's [`Browser.Page`](https://pkg.go.dev/github.com/go-rod/rod#Browser.Page)
supports — a new window instead of a tab, a background tab, or a non-default
size:

```crystal
# A new window instead of a tab (go's `TargetCreateTarget{NewWindow: true}`)
window = browser.page(Cdp::Target::CreateTarget.new("", new_window: true))

# A background tab that loads while the current page keeps running
tab = browser.page(Cdp::Target::CreateTarget.new("https://example.com", background: true))
```

The creation URL is always `about:blank`; a non-empty `url` is navigated
afterwards. The plain `page` / `page("about:blank")` form does not re-navigate a
target that CDP already opened there. See
[`examples/page-options/main.cr`](examples/page-options/main.cr).

### Tracing, logging, and debugging

Enable tracing to log spans such as `[wait]`, `[input]`, and `[query]` while
drawing an overlay on the page:

```crystal
browser.trace(true)
```

The default logger matches Go's `DefaultLogger`
(`log.New(os.Stdout, "[rod] ", log.LstdFlags)`):

```text
2026/11/23 04:34:41 [rod] [wait] load <Page…>
```

Pass a Crystal `Log` or `Rod::Util::Utils` logger to `browser.logger(...)` when
you want a custom sink; `Log.setup("rod", ...)` overrides the default backend.
`Browser#serve_monitor` starts the local monitor, and `Page#expose_helpers` /
`Page#overlay` expose the dev helpers used by tracing. See
[Architecture](docs/architecture.md#tracing-and-default-logging).

### Query timeout behavior

`element_r` / `must_element_r` follow page/query timeout settings the same way
as other query helpers. When no match exists, they fail with timeout instead of
looping indefinitely.

### Download example

The end-to-end download example is available at
[`examples/compare-chromedp/download_file/main.cr`](examples/compare-chromedp/download_file/main.cr).
It relies on browser download events (enabled through `Browser#wait_download`)
and writes the downloaded bytes after the browser reports completion.

### Examples

Runnable examples mirror `vendor/rod/lib/examples` and live under
[`examples/`](examples):

- [`examples/page-options/main.cr`](examples/page-options/main.cr) — page
  creation options (new window, background tab).
- [`examples/compare-chromedp/download_file/main.cr`](examples/compare-chromedp/download_file/main.cr)
  — downloads through browser events.
- [`examples/e2e-testing/calculator.cr`](examples/e2e-testing/calculator.cr) —
  end-to-end browser test.
- [`examples/compare-chromedp/`](examples/compare-chromedp) — Chromedp-parity
  examples (click, cookie, emulate, eval, headers, keys, logic, pdf, proxy,
  remote, screenshot, submit, subtree, text, upload, visible).
- [`examples/connect-browser/main.cr`](examples/connect-browser/main.cr),
  [`examples/custom-launch/main.cr`](examples/custom-launch/main.cr),
  [`examples/custom-websocket/main.cr`](examples/custom-websocket/main.cr),
  [`examples/launch-managed/main.cr`](examples/launch-managed/main.cr) — browser
  connection and launch modes.

Build all examples with `make examples`, build one with
`make example EXAMPLE=compare-chromedp/click`, or typecheck them with
`make check-examples`. For more usage examples, see the upstream
[go-rod documentation](https://go-rod.github.io/) and the Crystal specs under
[`spec/`](spec).

## Development

```bash
make install   # shards install
make format    # crystal tool format --check src spec examples bin
make lint      # ameba --fix, then ameba
make test      # crystal spec
make check-examples  # compile every example (they are not part of `make test`)
make examples  # build example binaries into temp/examples, incrementally
make clean     # rm -rf ./temp/*
```

Specs that drive a browser borrow one pooled Chrome
(`spec/support/live_browser_pool.cr`), so the suite does not launch a browser per
example. Use `ROD_CHROME_BIN` to point at a non-default Chrome and
`ROD_POOL_STATS=1` to see how many browsers a run launched; see
[docs/testing.md](docs/testing.md).

Parity runs through the installed `porting-parity` skill and versioned `porting`
CLI (see [`AGENTS.md`](AGENTS.md#parity-tooling)):

```bash
export SKILL_DIR="$HOME/.config/opencode/skills/porting-parity"
export PORTING_BIN="$(sh "$SKILL_DIR/scripts/resolve.sh")"
make porting-inventory
make porting-audit
make porting-reconcile
```

Start with [docs/resuming.md](docs/resuming.md) to pick up work, and
[docs/development.md](docs/development.md) for project layout, upstream pinning,
and parity workflows. Released changes are listed in
[CHANGELOG.md](CHANGELOG.md).

## Documentation

- [Resuming work](docs/resuming.md) — first steps in a new session, ledger and
  gates.
- [Architecture](docs/architecture.md) — shared state, element contexts,
  tracing/logging and launcher lifecycle.
- [Development](docs/development.md) — project layout, local workflow, parity
  ledger, CDP generation entry point.
- [Coding Guidelines](docs/coding-guidelines.md) — parity-first conventions and
  Crystal style.
- [Testing](docs/testing.md) — gates, pooled live-browser harness, flake
  reproduction and Porting test rules.
- [CDP generation](docs/generation.md) — protocol generation and pinned vintages.
- [PR Workflow](docs/pr-workflow.md) — branch, gate and commit checklist.
- [Porting plan](plans/parity.md) — live **Where we are** / **Next up** entrypoint.
- [Audit playbook](plans/parity/audit-playbook.md) — parity audit recipes,
  gotchas and porting traps.
- [Baseline and tooling](plans/parity/baseline-and-tooling.md) — baseline counts,
  Porting adoption provenance and structural divergences.
- [Documented divergences](plans/parity/divergences.md) — rationale for
  `intentional_divergence` and upstream-skipped test rows.
- [Changelog](CHANGELOG.md)
- [Agent instructions](AGENTS.md) (also reachable as `CLAUDE.md`).
- [Upstream Go README](vendor/rod/README.md)

## Contributing

1. Fork the repository
2. Create a feature branch
3. Make behavior-faithful changes and port the matching upstream tests
4. Run the gates: `make format && make lint && make test`, plus
   `make check-examples` and the Porting gates when relevant
5. Submit a pull request — see [docs/pr-workflow.md](docs/pr-workflow.md)

## License

MIT - see [LICENSE](LICENSE) for details.

## Attribution

This project ports code from [go-rod/rod](https://github.com/go-rod/rod) (MIT
licensed). The original source is preserved in `vendor/rod`; see the
[upstream README](vendor/rod/README.md) for upstream features, documentation and
sponsors.
