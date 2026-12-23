# Phase 72 — Input trace span ordering and Go formatting ✅

> **Status: archived snapshot — completed** (2026-12-23). Current work and next
> steps live in [plans/parity.md](../../parity.md).

- [x] Aligned input trace placement with go: `Element#click` traces only after
  `Hover` + `WaitEnabled` (`element.go:100-119`); `Element#tap` after
  `ScrollIntoView` + `WaitEnabled` + `WaitInteractable` (`element.go:121-143`);
  `SelectText`/`SelectAllText`/`Select` focus before tracing and slow motion
  (`element.go:222-254`, `330-351`); `InputTime`/`InputColor` run
  focus/`WaitEnabled`/`WaitWritable` before tracing (`element.go:288-327`).
- [x] Aligned trace labels with go's formatting: `Element#set_files` renders
  paths as `[a b]` (go `%v` on `[]string`, `element.go:404-420`) and
  `Mouse#scroll` renders `scroll (10.00, 20.00)` (`%.2f`, `input.go:288-321`),
  with the span created under the mouse lock like go.
- [x] Red-green spec `spec/input_trace_parity_spec.cr` (7 examples): before the
  change, failing preconditions still emitted spans (6 failures); after the
  change all pass, including span-before/after ordering and both Go formats.
- [x] Ledger rows for `Element.Click/Tap/SelectText/SelectAllText/InputTime/
  InputColor/SetFiles/Select` and `Mouse.Scroll` updated through `porting
  update` (notes + `spec/input_trace_parity_spec.cr` test ref), exported with
  `make porting-export`; store revision
  `f2be118b12f933eb048ad1aaf17d0b61` now number 12; audit clean.
- [x] Gates: `make format`, `make lint`, `make test` (773 examples, 0 failures),
  `make check-examples`, `make porting-inventory`, `make porting-audit`,
  `make porting-reconcile`.
- Upstream: `go-rod/rod d38c753`.
