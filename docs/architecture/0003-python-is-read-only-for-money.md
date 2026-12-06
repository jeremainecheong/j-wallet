# 0003. Python services cannot move money, and must keep the GIL off

Status: accepted (2026-12-06)

## Decision

- Python services connect as the `python_recon` role: `SELECT` on the ledger schema, and
  `SELECT, INSERT, UPDATE` on `recon` and `reporting` only (`db/migrations/0001_schemas_and_roles.sql`).
  An attempt to write the ledger fails with a privilege error.
- Every Python service calls `jwallet_common.runtime.report()` at startup, which logs whether the build
  is free-threaded and whether the GIL is actually off, and warns when an extension has re-enabled it.
- CI runs the Python suite on both 3.14t and 3.14. The Docker image builds 3.14t by default and 3.14
  with `--build-arg PY=3.14`, from the same code, so benchmarks compare like with like.

## Consequences

- Recon findings are written as `recon.exceptions` for a person or a Ruby workflow to act on; nothing is
  auto-corrected.
