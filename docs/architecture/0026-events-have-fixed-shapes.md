# 0026. Versioned event schemas

Status: accepted (2027-01-01)

## Context

Core publishes what happened as events ([0002](0002-outbox-via-changefeeds.md)). Other services and shops' servers read them. The
only definition of an event was the code that wrote it, so a renamed field in core could silently stop emails or webhooks without
anybody noticing until a customer complained.

## Decision

**Each event has a schema file.** `ruby/gems/jwallet-shared/events/<topic>/<event_type>.v<version>.json` is a JSON Schema: every
field, its type, and whether it is always there. Unknown fields are an error for the service that writes the event, and not for
one that reads it. There are 66. The messages in Kafka did not change: they are still plain JSON.

**Every event is validated when it is written**, by our own small validator, inside the transaction that writes it. The registry
is not called at that moment, so a registry outage does not affect payments.

**An invalid event is held, and the payment goes through.** The ledger is correct even if the event is not. The event is saved
under a topic that is not published, an alert fires, and `bin/held-events` in core releases it once it is corrected
([runbook](../runbooks/webhooks-and-emails.md#eventsheld)). In specs it raises an error, so mistakes should be found there.

**A schema registry rejects breaking changes.** It compares a changed schema with every earlier version, and the rule is
`FORWARD_TRANSITIVE`: a consumer of any older schema can also read the new one. `make check-events` runs this check against a
temporary registry before merging, and a release publishes the schemas before the new version starts.

## Changing an event

| Change | What to do |
| --- | --- |
| Add a field | Add it to the file, and to `required` if it is always sent |
| Add a value to a list, such as a new way to pay | Add it to `x-values`. Readers must accept values they do not know |
| Drop, rename or retype a field | Keep the file. Add `<event_type>.v2.json` beside it, and send both until every consumer has migrated |
| Add an event | Add its file. Without one, specs fail |
| Stop sending an event | Set `"deprecated": true` in one release, and delete the file in a later one |

A topic that does not come from the outbox gets a folder too. Its files describe the whole message.

## Which registry

[Apicurio Registry](https://github.com/Apicurio/apicurio-registry), under Apache 2.0, so it is free to run. It keeps the schemas in Kafka
and needs no database of its own.

- [Confluent Schema Registry](https://github.com/confluentinc/schema-registry) is the best known. Its Community License is
  [not open source](https://www.confluent.io/confluent-community-license-faq/): it is free to use but not to offer as a competing service.
- [Karapace](https://github.com/Aiven-Open/karapace) is also Apache 2.0 and would also be suitable.

All three offer the same API, and we use no other, so changing the registry only means changing a URL.

CockroachDB can write Avro and register its schemas itself. But it would describe our payload as a single text field, which gives
no protection.

## Consequences

- The check costs less than 0.1 ms for each payment. Over 600 payments each way, alternating on one 4 vCPU machine, the median was
  24.1 ms with it and 24.1 to 24.2 ms without.
- The registry takes about 360 MB of memory. It runs in `make stack` (http://localhost:8086) and in the full Kubernetes setups.
- **The public servers do not run it.** It has no sign-in, and they are small. Events are still checked there, since the files
  ship with the code. The compatibility check happens before merging.
- A held event arrives later than newer ones about the same order. Consumers already handle that.
- The registry compares structure, not meaning. If `amount_minor` started to include tax, it would not be detected.
