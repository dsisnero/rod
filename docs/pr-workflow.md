# PR Workflow

1. Pick the next item from the **Next up** list in `plans/parity.md`.
2. Implement behavior-faithful changes against `vendor/rod`.
3. Port or update the matching upstream tests as specs.
4. Run the gates: `make format`, `make lint`, `make test`, and the porting
   gates (`make porting-inventory`, `make porting-audit`,
   `make porting-reconcile`).
5. Update the Porting ledger through the CLI for the feature's symbols, run
   `make porting-export` to refresh `plans/inventory/go_baseline.json`, and
   refresh the **Where we are** block in `plans/parity.md`.
6. Add the user-visible change to the `Unreleased` section of `CHANGELOG.md`,
   and update `README.md` / relevant docs when usage, links or behavior changed.
7. Commit focused changesets with a `port: <feature>` message (see
   `AGENTS.md`), then push.
