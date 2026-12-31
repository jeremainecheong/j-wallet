# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/flaskconical-dark.svg"><img src="../docs/images/icons/flaskconical-light.svg" width="26" alt=""></picture> Cross-service tests

- `chaos/`: fault tests (lost responses, duplicate and reordered requests and webhooks, core killed mid-load),
  each asserting one financial effect. See chaos/README.md.
- `e2e/`: buyer checkout by card with every process real and Stripe faked: a card payment must reach a
  final status on its own (no hand-started workflows). See e2e/README.md.
- `security/`: known holes in dependencies and secrets in git history. Run `make security`; needs no stack.
- `recovery/`: lose things on purpose while payments run, and measure the outage and what is lost.
  `make kill-drill` kills core, edge, Redis and the database in turn; `make restore-drill` restores the
  database from its backups on a new server and compares it to the cent. `canary_drill.sh` releases versions of core
  that are broken on purpose (`faults/`) and checks that each stops by itself. Results: docs/scorecard.md.
  `make queue-drill` sends a Kubernetes cluster a rush of sales, to see workers being added and leaving again;
  `test/recovery/queue_drill.sh kill` and `hang` kill the autoscaler and a worker, and add a shop that never answers.
- `regions/`: one database over three simulated regions, which are lost and cut off while customers pay. `make regions regions-drill`,
  see regions/README.md.
- `ledger_log/`: what every program must agree on about the sealed log (`vectors.json`), and `make tamper-drill`, which changes the
  past of our own books in ten ways and shows who notices.
- `reports/`: `make reports-drill` breaks the way into ClickHouse piece by piece while customers pay and shops read their
  reports. A judge holds every report against the sales that were confirmed before it and begun after it.
- `lake/`: `make test-lake` tries the data lake against a real database and storage. `make lake-drill` kills its loader, its storage and
  its changefeeds while shops sell and customers leave, and then compares every row. `make lake-logins-drill` gives it
  database logins from a real Vault that end after 45 seconds.
- `load/`: how to run `jwallet-loadgen` and read its report (distinct committed payments/s, p99, expected
  declines, technical errors and retries reported separately; every balance reconciled afterwards, or the
  run is void). See load/README.md.
- `features/`: how fast a feature switch works, and a broken way of paying that turns itself off (`make feature-drill`).
- `mesh/`: on Kubernetes, `make mesh-drill` takes every service's identity and tries every port of every service, then listens on the
  machine's network for anything readable. `make mesh-kill-drill` kills the encrypting proxy, and releases without the certificate server, while
  people pay.
- `vault/`: `make login-drill` runs a Ruby and a Python service with database logins that last 12 seconds, against a real Vault and a real
  CockroachDB on this machine: replaced, forged, guessed, cut off, and Vault gone for longer than a login lasts. `make login-cluster-drill`
  does the worst of it on Kubernetes while people pay.
- `correctness/`: known mistakes put into a real core, to show that `jwallet-loadgen torture` notices them
  (`make torture-mistakes`). What is proven, tested and neither: docs/correctness.md.
- Our own ledger engine has its simulator with it, in python/packages/jwallet_engine: `make engine-simulate`,
  `make engine-mistakes` and `make engine-drill`.
- `shadow/`: `make shadow` tries a new core on what the running one is being asked, on two copies of its database, and compares
  every answer and every table. `make shadow-mistakes` puts known mistakes into the new one and counts how many that notices.
  See shadow/README.md.
