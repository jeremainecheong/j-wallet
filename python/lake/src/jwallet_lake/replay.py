"""Sends events of the past through Kafka again, for something new that wants to have seen them all.

They go to a topic of their own and never to a live one, or every customer would get last year's emails again.
Each message is what the live topic carried, without the fields the lake does not keep.
"""

import json
import re
from collections.abc import Iterator
from datetime import datetime

from confluent_kafka import Producer
from pyspark.sql import DataFrame, SparkSession
from pyspark.sql import functions as f


def past(spark: SparkSession, start: datetime, end: datetime, types: list[str]) -> DataFrame:
    rows = spark.table("events").where((f.col("created_at") >= f.lit(start)) & (f.col("created_at") < f.lit(end)))
    if types:
        rows = rows.where(f.col("event_type").isin(types))
    return rows.orderBy("created_at", "event_id")


def message(row) -> tuple[bytes, bytes]:
    """(key, value), as the database's changefeed writes them."""
    value = {
        "created_at": row.at,
        "event_id": row.event_id,
        "event_type": row.event_type,
        "partition_key": row.partition_key,
        "payload": json.loads(row.payload),
        "schema_version": row.schema_version,
        "traceparent": None,
    }
    return json.dumps([row.partition_key]).encode(), json.dumps(value, ensure_ascii=False).encode()


def messages(rows: DataFrame) -> Iterator[tuple[bytes, bytes]]:
    at = f.date_format("created_at", "yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'").alias("at")
    asked = rows.select(at, "event_id", "event_type", "partition_key", "payload", "schema_version")
    return map(message, asked.toLocalIterator(prefetchPartitions=True))


def send(rows: DataFrame, brokers: str, topic: str) -> int:
    if re.match(r"jwallet\.", topic):
        raise SystemExit(f"{topic} is a live topic; use a name of your own, such as replay.{topic}")
    producer = Producer({"bootstrap.servers": brokers, "enable.idempotence": True, "compression.type": "zstd", "linger.ms": 50})
    lost = []
    sent = 0
    for key, value in messages(rows):
        while True:
            try:
                producer.produce(topic, value, key, on_delivery=lambda error, _: error and lost.append(error))
                break
            except BufferError:
                producer.poll(1)
        producer.poll(0)
        sent += 1
    if producer.flush(60) or lost:
        raise SystemExit(f"Kafka did not take all of them: {lost[:1] or 'no answer'}")
    return sent
