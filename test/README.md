# Cross-service tests

- `acceptance/`: scenarios 1 to 9 from the architecture (wallet race, lost response, crash before notify,
  concurrent refunds, balances from postings, duplicate webhooks, lost payout response, KYB failure after a
  sale, reporting rebuild), driving only the public APIs.
- `chaos/`: fault tests (lost responses, duplicate and reordered requests and webhooks, core killed mid-load),
  each asserting one financial effect. See chaos/README.md.
- `e2e/`: buyer checkout by card with every process real and Stripe faked: a card payment must reach a
  final status on its own (no hand-started workflows). See e2e/README.md.
- `security/`: known holes in dependencies and secrets in git history. Run `make security`; needs no stack.
- `load/`: how to run `jwallet-loadgen` and read its report (distinct committed payments/s, p99, expected
  declines, technical errors and retries reported separately; every balance reconciled afterwards, or the
  run is void). See load/README.md.
