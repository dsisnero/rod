# Coding Guidelines

## Parity first

- Preserve upstream Go behavior; prefer semantic parity over style refactors.
- Keep API shape and error behavior aligned with `vendor/rod` contracts.
- Use Crystal idioms only when they do not change observable behavior.
- `must_*` helpers and their `!` aliases must stay behaviorally equivalent
  (`page!` ↔ `must_page`, `element!` ↔ `must_element`,
  `Rod::Util::Launcher.new_managed!` ↔ `must_new_managed`, `Pool#get!` ↔
  `must_get`). Examples spell the fluent calls with the alias
  (`page.element!("…").click!`); specs keep the explicit `must_*` spelling so a
  failure points at the helper under test.
- For query methods, make timeout/cancellation behavior explicit and tested.
- Keep trace spans where go defers them and match go's trace/log wording and
  formatting (`[wait]` labels, `%v` slice text, `%.2f` numbers). The default
  browser logger writes go's `DefaultLogger` shape
  (`<date> <time> [rod] <message>`) to stdout while preserving custom
  `Log.setup("rod", ...)` backends.
- Preserve go's variadic argument semantics where the port matches an upstream
  signature, for example `Browser#must_page(*url)` joins URL parts with `/`.
- `<-ch` in Go is an immediately-ready branch once `ch` is *closed*, and the
  receive just returns. Crystal's `Channel#receive` raises `Channel::ClosedError`
  instead, so any channel that can be closed (a context's `done`, a subscription
  hub's shutdown signal) must be awaited with `receive?`. Keep bare `receive`
  where a close *should* fail loudly, matching Go's panic on a send to a closed
  channel.

## Crystal style

- Format with `crystal tool format`; lint with `ameba --fix` then `ameba`.
- Follow Crystal naming: `snake_case` for methods/variables, `CamelCase` for
  types; match upstream exported names with `must_` prefixes and predicate `?`
  methods where they map cleanly.
- Prefer the standard library over hand-rolled helpers.
- Use the type system instead of casts: avoid `as` unless narrowing is
  genuinely required, and prefer `nil`-aware APIs (`receive?`, `[]?`) over bare
  `not_nil!`.
- Add concise `#` doc comments for public methods and for non-obvious parity
  logic (note the Go symbol being mirrored when names differ).

## Specs

- Port and keep tests as first-class artifacts; see
  [testing.md](testing.md) for the Go → Crystal porting rules.
- Do not weaken assertions to make a spec pass.
- Live specs borrow the pooled browser (`RodSpec.with_live_browser`) instead of
  launching one per example; use `RodSpec.with_isolated_browser` for examples
  that change browser-wide state or kill the browser. Never gate a ported
  example behind an env flag.
