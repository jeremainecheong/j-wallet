# jwallet_projector

Kafka consumers that build `reporting.*` read models, one thread per partition. Added in phase 2.
Runs with the GIL on until a `confluent-kafka` release with free-threading support ships.
