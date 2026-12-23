# Phase 70 — `must_page` joins variadic URL parts like go ✅

> **Status: archived snapshot — completed** (2026-12-23). Current work and next
> steps live in [plans/parity.md](../../parity.md).

- [x] Ported go's variadic `Browser.MustPage(url ...string)` (`must.go:69-73`):
  `Rod::Browser#must_page` now accepts splatted URL parts and joins them with
  `/`. `page!` inherits the variadic forwarding through `method_missing`.
- [x] Added red-green characterization spec `spec/must_page_parity_spec.cr`:
  before the change `must_page("https://example.test", "path", "to", "page")`
  failed to compile with no matching overload; after the change it passes the
  joined `"https://example.test/path/to/page"` to `page`. Single/empty and
  `page!` forwarding are covered too (3 examples, 0 failures).
- [x] Ledger row `must.go::method::Browser.MustPage` updated via `porting update`
  (notes + `test` reference to the new spec), then exported with
  `make porting-export`; `make porting-audit` remains clean. Store revision
  advanced to `f2be118b12f933eb048ad1aaf17d0b61` number 1.
- [x] Gates: `make format`, `make lint`, `make test` (764 examples, 0 failures),
  `make porting-inventory`, `make porting-audit`, `make porting-reconcile`.
- Upstream: `go-rod/rod d38c753`.
