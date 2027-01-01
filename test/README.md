# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/flaskconical-dark.svg"><img src="../docs/images/icons/flaskconical-light.svg" width="26" alt=""></picture> Cross-service tests

- `chaos/`: fault tests (lost responses, duplicate and reordered requests and webhooks, core killed mid-load),
  each asserting one financial effect. See chaos/README.md.
- `e2e/`: buyer checkout by card with every process real and Stripe faked: a card payment must reach a
  final status on its own (no hand-started workflows). See e2e/README.md.
- `security/`: known vulnerabilities in dependencies and secrets in git history. Run `make security`; needs no stack.
- `recovery/`: failure drills during payments, measuring downtime and data loss. `make kill-drill` kills core, edge, Redis and the
  database in turn; `make restore-drill` restores the database from its backups on a new server and compares it to the cent.
  `canary_drill.sh` releases deliberately broken versions of core (`faults/`) and checks that each release stops automatically.
  Results: docs/scorecard.md. `make queue-drill` sends a sudden increase in sales to a Kubernetes cluster to test that workers are
  added and removed; `test/recovery/queue_drill.sh kill` and `hang` kill the autoscaler and a worker, and add a shop that never
  answers.
- `regions/`: one database across three simulated regions, which fail or lose their network during payments.
  `make regions regions-drill`, see regions/README.md.
- `ledger_log/`: test vectors for the Merkle log that every implementation must match (`vectors.json`), and `make tamper-drill`,
  which alters past ledger data in ten ways and shows which checks detect it.
- `reports/`: `make reports-drill` breaks each part of the ClickHouse pipeline during payments and report requests. It checks
  every report against the sales confirmed before the request and started after it.
- `lake/`: `make test-lake` tests the data lake against a real database and storage. `make lake-drill` kills its loader, its
  storage and its changefeeds during sales and account deletions, and then compares every row. `make lake-logins-drill` gives it
  database credentials from a real Vault that expire after 45 seconds.
- `load/`: how to run `jwallet-loadgen` and read its report (distinct committed payments/s, p99, expected
  declines, technical errors and retries reported separately; every balance reconciled afterwards, or the
  run is void). See load/README.md.
- `features/`: how quickly a feature flag takes effect, and automatic shutdown of a broken payment feature (`make feature-drill`).
- `mesh/`: on Kubernetes, `make mesh-drill` uses every service's identity to try every port of every service, then captures
  traffic on the machine's network and looks for unencrypted data. `make mesh-kill-drill` kills the encrypting proxy, and releases
  without the certificate server, during payments.
- `vault/`: `make login-drill` runs a Ruby and a Python service with database credentials that last 12 seconds, against a real
  Vault and a real CockroachDB on this machine. It tests rotation, forged and guessed credentials, revocation, and a Vault outage
  longer than a credential lasts. `make login-cluster-drill` runs the most severe of these on Kubernetes during payments.
- `correctness/`: known faults added to a real core, to show that `jwallet-loadgen torture` detects them
  (`make torture-mistakes`). What is proven, tested and not covered: docs/correctness.md.
- The ledger engine and its simulator are in python/packages/jwallet_engine: `make engine-simulate`, `make engine-mistakes` and
  `make engine-drill`.
- `shadow/`: `make shadow` runs a new core on the live requests of the running one, on two copies of its database, and compares
  every answer and every table. `make shadow-mistakes` adds known faults to the new version and counts how many are detected. See
  shadow/README.md.
