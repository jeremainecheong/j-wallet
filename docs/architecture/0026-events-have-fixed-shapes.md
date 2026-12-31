# 0026. Events have fixed shapes

Status: accepted (2027-01-01)

## Context

Core announces what happened by writing events ([0002](0002-outbox-via-changefeeds.md)). Other services and shops' servers read them.
Nothing said what an event contains except the code that wrote it, so a renamed field in core could silently stop emails or webhooks, and
nobody would know until a customer asked.

## Decision

**Each event has a file.** `ruby/gems/jwallet-shared/events/<topic>/<event_type>.v<version>.json` is a JSON Schema: every field, its
type, and whether it is always there. Unknown fields are an error for the service that writes the event, and not for one that reads it.
There are 66. What travels through Kafka did not change: it is the same plain JSON.

**Every event is checked as it is written**, by our own small checker, inside the transaction that writes it. Nothing asks the registry
at that moment, so a registry that is down stops nobody.

**An event that does not fit is held, and the payment goes on.** The money is right even when the message about it is not. The event is
saved under a topic that is not published, an alert says so, and `bin/held-events` in core sends it on once it is put right
([runbook](../runbooks/webhooks-and-emails.md#eventsheld)). In specs it is an error instead, so a mistake should be found there.

**A schema registry refuses changes that would break a reader.** It compares a changed file with every earlier one, and the rule is
`FORWARD_TRANSITIVE`: whoever reads any older shape can also read the new one. `make check-events` asks a throwaway registry before
merging, and a release publishes the files before the new version starts.

## Changing an event

| Change | What to do |
| --- | --- |
| Add a field | Add it to the file, and to `required` if it is always sent |
| Add a value to a list, such as a new way to pay | Add it to `x-values`. Readers must accept values they do not know |
| Drop, rename or retype a field | Leave the file. Add `<event_type>.v2.json` beside it, and send both until every reader has moved |
| Add an event | Add its file. Without one, specs fail |
| Stop sending an event | Set `"deprecated": true` in one release, and delete the file in a later one |

A topic that does not come from the outbox gets a folder too. Its files describe the whole message.

## Which registry

[Apicurio Registry](https://github.com/Apicurio/apicurio-registry), under Apache 2.0, so it is free to run. It keeps the schemas in Kafka
and needs no database of its own.

- [Confluent Schema Registry](https://github.com/confluentinc/schema-registry) is the best known. Its Community License is
  [not open source](https://www.confluent.io/confluent-community-license-faq/): it is free to use but not to offer as a competing service.
- [Karapace](https://github.com/Aiven-Open/karapace) is also Apache 2.0 and would do as well.

All three speak the same API, and it is the only one we use, so changing registry means changing an address.

CockroachDB can write Avro and register its schemas itself. It would describe our payload as one piece of text, which protects nobody.

## Consequences

- The check costs less than 0.1 ms for each payment. Over 600 payments each way, taken in turns on one 4 vCPU machine, the median was 24.1 ms with
  it and 24.1 to 24.2 ms without.
- The registry takes about 360 MB of memory. It runs in `make stack` (http://localhost:8086) and in the full Kubernetes setups.
- **The public servers do not run it.** It has no sign-in, and they are small. Events are still checked there, since the files ship with
  the code. The comparison with earlier shapes happens before merging.
- A held event arrives later than newer ones about the same order. Readers already cope with that.
- The registry compares shapes, not meanings. If `amount_minor` started to include tax, nothing here would notice.
