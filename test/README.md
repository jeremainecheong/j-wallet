# Cross-service tests

- `acceptance/`: scenarios 1 to 9 from the architecture (wallet race, lost response, crash before notify,
  concurrent refunds, balances from postings, duplicate webhooks, lost payout response, KYB failure after a
  sale, reporting rebuild), driving only the public APIs.
- `chaos/`: Toxiproxy configs in front of Stripe, a webhook replayer that duplicates, delays and reorders
  events, and pod-kill scripts.
- `load/`: loadgen profiles and the report template (distinct committed payments/s, p99, expected
  declines, technical errors and retries reported separately; every balance reconciled afterwards).
