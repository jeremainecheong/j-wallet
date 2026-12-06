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
