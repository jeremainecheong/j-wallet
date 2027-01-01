# 0005. Separate Postgres database for Temporal

Status: accepted (2026-12-06)

Temporal does not list CockroachDB as a supported persistence store, and keeping it separate means a
Temporal problem cannot touch the ledger. Locally it runs `temporalio/auto-setup` against a small
Postgres container. `auto-setup` stops at 1.29; upgrading past it means switching to `temporalio/server`
plus `temporalio/admin-tools` for schema setup.
