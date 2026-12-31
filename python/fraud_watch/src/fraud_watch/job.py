"""The patterns as a Flink job: Kafka in, Kafka out.

    jwallet.risk-checks.v1  ->  each stage, spread by its key  ->  jwallet.risk-findings.v1

Flink's part is what is hard to write by hand: memory for millions of keys,
spread over processes, saved together with the place in Kafka (a checkpoint), so
that after a crash both go back to the same moment and nothing is missed. What
is read again gives the same findings, and core keeps one row for each, so
reading twice changes nothing.

Time is when core made the check, never when we read it. A finding does not
wait for the watermark: every step judges again whenever something arrives, late
or not. The watermark only says what can be forgotten.
"""

import json
import logging
import os
import time
import uuid
from pathlib import Path

from pyflink.common import Duration, Types, WatermarkStrategy
from pyflink.common.serialization import SimpleStringSchema
from pyflink.common.watermark_strategy import TimestampAssigner
from pyflink.datastream import StreamExecutionEnvironment, TimeDomain
from pyflink.datastream.connectors.base import DeliveryGuarantee
from pyflink.datastream.connectors.kafka import (
    KafkaOffsetsInitializer,
    KafkaRecordSerializationSchema,
    KafkaSink,
    KafkaSource,
)
from pyflink.datastream.functions import FlatMapFunction, KeyedProcessFunction
from pyflink.datastream.state import ValueStateDescriptor

from .checks import NotACheck, parse
from .patterns import MINUTE, PATTERNS, Finding, Stage

log = logging.getLogger("fraud_watch")

CHECKS = "jwallet.risk-checks.v1"
FINDINGS = "jwallet.risk-findings.v1"
# Part of every operator's name in a checkpoint. Raise it when what a step
# remembers changes shape: the job then starts that memory afresh instead of
# failing to read the old one.
MEMORY = "v1"


class Read(FlatMapFunction):
    def open(self, context):
        self.unreadable = context.get_metrics_group().counter("unreadable")

    def flat_map(self, message):
        try:
            check = parse(message, time.time() * 1000)
        except NotACheck as error:
            # Never the message: it says who paid where.
            log.warning("skipped a message that is not a check: %s", error)
            self.unreadable.inc()
            return
        if check:
            yield check


class WhenChecked(TimestampAssigner):
    def extract_timestamp(self, value, record_timestamp):
        return value.at


class Remember(KeyedProcessFunction):
    """Runs a stage's step on what Flink remembers for the key."""

    def __init__(self, stage: Stage, late: int):
        self.step = stage.step
        self.settle = stage.settle
        self.keep = stage.step.keep + late

    def open(self, context):
        self.memory = context.get_state(ValueStateDescriptor("memory", Types.PICKLED_BYTE_ARRAY()))
        self.late = context.get_metrics_group().counter("too_late")

    def process_element(self, value, context):
        _, part, at = value
        clock = context.timer_service()
        if at + self.keep <= clock.current_watermark():
            self.late.inc()
            return
        memory = self.memory.value() or {}
        outputs = self.step.add(memory, part)
        self.memory.update(memory)
        # One a minute for each key at the most: Flink keeps equal timers once.
        clock.register_event_time_timer((at + self.keep) // MINUTE * MINUTE + MINUTE)
        yield from outputs

    def on_timer(self, timestamp, context):
        memory = self.memory.value()
        if memory is not None:
            self.step.forget(memory, timestamp - self.keep)
            if memory:
                self.memory.update(memory)
            else:
                self.memory.clear()
        return []  # Flink wants something to go through


class RememberAndSettle(Remember):
    """The same for keys so busy that their readers would drown.

    The first output goes out at once, later ones at most once in `settle`
    milliseconds, the newest for each minute. Only for steps whose outputs are
    totals so far, where a newer one says all that an older one did.
    """

    def open(self, context):
        super().open(context)
        self.waiting = context.get_state(ValueStateDescriptor("waiting", Types.PICKLED_BYTE_ARRAY()))

    def process_element(self, value, context):
        outputs = list(super().process_element(value, context))
        if not outputs:
            return
        waiting = self.waiting.value()
        if waiting is None:
            yield from outputs
            waiting = {}
            clock = context.timer_service()
            clock.register_processing_time_timer(clock.current_processing_time() + self.settle)
        else:
            waiting |= {output.minute: output for output in outputs}
        self.waiting.update(waiting)

    def on_timer(self, timestamp, context):
        if context.time_domain() == TimeDomain.EVENT_TIME:
            yield from super().on_timer(timestamp, context)
            return
        waiting = self.waiting.value()
        if waiting:
            yield from waiting.values()
            self.waiting.update({})
            context.timer_service().register_processing_time_timer(timestamp + self.settle)
        else:
            self.waiting.clear()


class SortByKey(FlatMapFunction):
    """(key, what goes there, when). Its own time travels along, as Flink's is lost where an output had to wait."""

    def __init__(self, stage: Stage):
        self.keys = stage.keys

    def flat_map(self, thing):
        for key, part in self.keys(thing):
            yield key, part, thing.at


def as_json(finding: Finding) -> str:
    """The id is the same for everything found about the same person or place, so the newest takes the place of the last."""
    id = uuid.uuid5(uuid.NAMESPACE_URL, f"jwallet:{finding.pattern}:{finding.kind}:{finding.value}")
    message = {"id": str(id), "event_type": "risk.found", "schema_version": 1, **finding._asdict()}
    return json.dumps(message, separators=(",", ":"))


def spread(things, stage: Stage, late: int):
    """Adds a stage and those after it. Gives the stream of what the last one finds."""
    run = RememberAndSettle if stage.settle else Remember
    outputs = (
        things.flat_map(SortByKey(stage))
        .uid(f"{stage.name}-keys-{MEMORY}")
        .name(f"{stage.name}: sort by key")
        .key_by(lambda row: row[0], key_type=Types.STRING())
        .process(run(stage, late))
        .uid(f"{stage.name}-{MEMORY}")
        .name(stage.name)
    )
    return spread(outputs, stage.then, late) if stage.then else outputs


def build(env: StreamExecutionEnvironment, brokers: str, late: int, *, until_end: bool = False) -> None:
    """until_end: stop at what is in the topic now (tests, measurements)."""
    source = (
        KafkaSource.builder()
        .set_bootstrap_servers(brokers)
        .set_topics(CHECKS)
        .set_group_id("fraud-watch")
        .set_starting_offsets(KafkaOffsetsInitializer.earliest())
        .set_value_only_deserializer(SimpleStringSchema())
        .set_property("partition.discovery.interval.ms", "60000")
    )
    if until_end:
        source = source.set_bounded(KafkaOffsetsInitializer.latest())
    times = (
        WatermarkStrategy.for_bounded_out_of_orderness(Duration.of_seconds(5))
        .with_timestamp_assigner(WhenChecked())
        .with_idleness(Duration.of_minutes(1))
    )
    checks = (
        env.from_source(source.build(), WatermarkStrategy.no_watermarks(), "checks")
        .uid("checks")
        .flat_map(Read())
        .uid("read")
        .name("read")
        .assign_timestamps_and_watermarks(times)
        .uid("when")
        .name("when")
    )
    sink = (
        KafkaSink.builder()
        .set_bootstrap_servers(brokers)
        .set_record_serializer(
            KafkaRecordSerializationSchema.builder()
            .set_topic(FINDINGS)
            .set_value_serialization_schema(SimpleStringSchema())
            .build()
        )
        .set_delivery_guarantee(DeliveryGuarantee.AT_LEAST_ONCE)
        .build()
    )
    first, *others = [spread(checks, stage, late) for stage in PATTERNS]
    first.union(*others).map(as_json, Types.STRING()).uid("write").name("write").sink_to(sink).uid("findings").name("findings")


def main() -> None:
    env = StreamExecutionEnvironment.get_execution_environment()
    if jar := os.environ.get("FRAUD_WATCH_KAFKA_JAR"):  # outside our image, which has it in Flink's own lib
        env.add_jars(Path(jar).resolve().as_uri())
    late = int(os.environ.get("FRAUD_WATCH_LATE_SECONDS", "3600")) * 1000
    build(
        env,
        os.environ.get("KAFKA_BROKERS", "localhost:9092"),
        late,
        until_end=os.environ.get("FRAUD_WATCH_UNTIL_END") == "1",
    )
    env.execute("fraud-watch")


if __name__ == "__main__":
    main()
