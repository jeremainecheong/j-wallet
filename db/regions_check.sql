-- Would every piece of the database live on if any one region were lost right now? A piece ("range") does while most of
-- its votes are outside that region. Both numbers have to be 0 (test/regions/run.sh waits for that):
--   would_be_lost    pieces with too many votes in one region. Copies take a minute or so to travel after a change,
--                    and longer with more data. Not 0 an hour later: a region is short of servers or disk.
--   led_from_afar    pieces of jwallet whose leader is not in the primary region, so that payments wait for trips there.
WITH pieces AS (
  SELECT range_id, voting_replicas, replicas, replica_localities, lease_holder_locality
    FROM [SHOW CLUSTER RANGES WITH DETAILS]
), votes AS (
  SELECT range_id, array_length(voting_replicas, 1) AS total, regexp_extract(place, 'region=([^,]+)') AS region
    FROM (SELECT range_id, voting_replicas, unnest(replicas) AS replica, unnest(replica_localities) AS place FROM pieces)
   WHERE replica = ANY (voting_replicas)
), held AS (
  SELECT range_id, region, total, count(*) AS here FROM votes GROUP BY range_id, region, total
)
SELECT (SELECT count(DISTINCT range_id) FROM held WHERE (total - here) * 2 <= total) AS would_be_lost,
       (SELECT count(*) FROM [SHOW RANGES FROM DATABASE jwallet WITH DETAILS]
         WHERE regexp_extract(lease_holder_locality, 'region=([^,]+)')
               != (SELECT region FROM [SHOW REGIONS FROM DATABASE jwallet] WHERE "primary")) AS led_from_afar;
