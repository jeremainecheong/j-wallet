# End-to-end tests

The buyer checkout card path with every process real except Stripe, which is the offline fake
(`python/packages/stripe_fake`): a merchant creates an order over REST, a buyer approves it by card over
GraphQL, and the attempt must reach a final status on its own (edge_api starts `PaymentWorkflow`, the
stripe_bridge worker calls the fake, core records the outcome). CI runs them in `ci-e2e.yml`.

```sh
make up migrate seed
test/e2e/start-stack.sh                       # core, workers, stripe_bridge, edge_api, stripe fake
set -a; . /tmp/e2e/env; set +a
cd python && uv run --python 3.14 pytest ../test/e2e -v
```

`test_stripe_flows.py` walks the rest of Stripe's surface the same way: the bank's confirmation step, authorise
then capture or void, a refund the buyer's bank returns, disputes won and lost, top-ups, buyer identity checks,
and a payout that reaches the bank (it triggers the Temporal schedules and moves the fake's clock). Its header
says how to run it against the stress stack.
