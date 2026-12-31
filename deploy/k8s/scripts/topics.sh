#!/usr/bin/env bash
# Splits the event topics into parts. Kafka gives each part to one reader of a group, so a topic
# in one part, which is what a changefeed makes by itself, can never be read by two at once.
# Twelve divides evenly among 1, 2, 3, 4 and 6 readers. Creates what is missing and adds
# parts to a topic that has fewer; Kafka cannot take any away. Safe to run any number of times.
#
# Adding parts moves some shops' and customers' events to another part, so for a moment two events of
# one shop can be read out of order. Every reader copes with that (docs/architecture/0002).
source "$(dirname "$0")/lib.sh"
PARTITIONS="${TOPIC_PARTITIONS:-12}"
TOPICS=(jwallet.payments.v1 jwallet.ledger.v1)

kc rollout status statefulset/kafka --timeout=300s >&2
# One shell inside the pod, with a small heap: the broker shares its memory limit.
kc exec -i kafka-0 -- env KAFKA_HEAP_OPTS=-Xmx128m bash -s -- "${PARTITIONS}" "${TOPICS[@]}" <<'SH'
set -euo pipefail
want="$1"; shift
topics() { /opt/kafka/bin/kafka-topics.sh --bootstrap-server kafka:19092 "$@"; }
there="$(topics --describe)"
for topic in "$@"; do
  has="$(sed -n "s/^Topic: ${topic//./\\.}\t.*PartitionCount: \([0-9]*\).*/\1/p" <<<"${there}")"
  if [[ -z "${has}" ]]; then
    topics --create --if-not-exists --topic "${topic}" --partitions "${want}" >/dev/null
    echo "${topic}: created with ${want} parts"
  elif ((has < want)); then
    topics --alter --topic "${topic}" --partitions "${want}" >/dev/null
    echo "${topic}: ${has} -> ${want} parts"
  else
    echo "${topic}: ${has} parts already"
  fi
done
SH
