# <picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/icons/monitor-dark.svg"><img src="../docs/images/icons/monitor-light.svg" width="26" alt=""></picture> Client libraries

| Directory | Package | Needs |
| --- | --- | --- |
| [`typescript`](typescript) | `jwallet` for Node | Node 20 |
| [`python`](python) | `jwallet` | Python 3.11 |
| [`ruby`](ruby) | `jwallet` gem | Ruby 3.2 |

None is on a public registry yet. All three have no runtime dependencies, offer
the same methods, and share these rules:

- Every method that changes something sends an `Idempotency-Key`. The library
  makes one, or you pass your own.
- A lost connection, a 429, a 5xx or a `contention` conflict is retried twice
  with the same key, waiting at least as long as `Retry-After` asks.
- Webhook signatures are checked in constant time and refused after 5 minutes.

## What is generated

[`ruby/edge_api/openapi/v1.yaml`](../ruby/edge_api/openapi/v1.yaml) describes the
API. `generate.rb` turns it into the TypeScript and Python types, the list of
event names in Ruby, and `web/public/openapi.json`, which the docs site reads.
Run it after every change to the description:

    ruby sdks/generate.rb          # needs Ruby 4.0
    make test-sdks                 # also fails when the output is out of date

Methods are written by hand. Each library has a test that fails when an
operation in the description has no method.

`testdata/webhook_signatures.json` holds signature cases every library must
agree on. `generate_vectors.rb` makes it with the signer that production uses.
