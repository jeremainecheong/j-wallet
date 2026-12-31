-- For both clusters, before a shop may move between them (docs/architecture/0025). Run once as root.
--
-- The copy learns from a changefeed that it has everything up to a moment. How soon it
-- hears that is most of the time a shop is closed while it switches: about 3 seconds
-- with CockroachDB's defaults, about 0.3 with these. They cost some CPU on an idle cluster.
SET CLUSTER SETTING kv.rangefeed.enabled = true;
SET CLUSTER SETTING kv.closed_timestamp.target_duration = '200ms';
SET CLUSTER SETTING kv.closed_timestamp.side_transport_interval = '50ms';
SET CLUSTER SETTING kv.rangefeed.closed_timestamp_refresh_interval = '50ms';
SET CLUSTER SETTING changefeed.resolved_timestamp.granularity = '50ms';
SET CLUSTER SETTING changefeed.min_highwater_advance = '0s';
SET CLUSTER SETTING changefeed.aggregator.flush_jitter = 0;
-- A changefeed normally steps aside when the database is busy, and at full load it stands still. But
-- a database that is too busy is the one a shop has to leave, so here it takes its turn like payments do.
SET CLUSTER SETTING changefeed.cpu.per_event_elastic_control.enabled = false;
SET CLUSTER SETTING kvadmission.rangefeed_catchup_scan_elastic_control.enabled = false;
