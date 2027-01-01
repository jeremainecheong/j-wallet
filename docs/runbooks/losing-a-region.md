# Region failover and recovery

For a database in three regions ([0035](../architecture/0035-losing-a-region-loses-nothing.md)). It does not apply to a
single-region setup.

## While the region is down

Payments continue without manual action. Within about ten seconds the next region leads the ledger and the load balancer sends
traffic there.

1. **Is only one region down?** Run `cockroach node status` in a working region. With two down, payments stop until one of them is
   back. Do not force a recovery. So far no confirmed payment is lost, but a forced restart could lose some.
2. **Is it lost or only isolated?** Clients that still reach an isolated region get no response there, never a wrong one. If the
   load balancer keeps sending traffic there, remove the region manually.
3. **Avoid losing a second region.** Stop releases, migrations and upgrades. [`db/regions_check.sql`](../../db/regions_check.sql)
   returns an error for as long as a server is down.
4. If Kafka, Temporal or Redis ran there, start them elsewhere ([stuck-money-work](stuck-money-work.md) describes what then
   recovers automatically).

5. **Payments are slow, about half a second each?** Some leaseholders moved to the third region instead of the secondary one.
   `led_from_afar` stays above 0 later on for the same reason. This is corrected at the servers' next replica scan
   (`COCKROACH_SCAN_INTERVAL`). To do it immediately, with the number of a store in the right region:
   `ALTER RANGE RELOCATE LEASE TO 5 FOR SELECT range_id FROM [SHOW RANGES FROM DATABASE jwallet]`.

## When the region comes back

Start its servers with their original disks. They catch up on missed changes, the leaseholders return after a minute or two, and
only then does core there report healthy (`near_data.changed` in its log) and receive traffic. Payments are slower in between,
because the leaseholders move one after the other.

Run `db/regions_check.sql` until both numbers are 0. Before that, losing another region may stop payments.

## When the region is permanently lost

Tested with Singapore permanently lost and replaced by Sydney. Payments continue during the procedure.

1. Start two servers in the new region, `--locality=region=ap-southeast-2,zone=...`. `SHOW REGIONS FROM CLUSTER` has to list it.
2. Reconfigure the database. The currently leading region becomes the primary one, and the new one the secondary:

   ```sql
   ALTER INDEX jwallet.integration.merchant_webhook_deliveries@merchant_webhook_deliveries_due CONFIGURE ZONE DISCARD;
   ALTER TABLE jwallet.reports.positions CONFIGURE ZONE DISCARD;
   ALTER DATABASE jwallet DROP SECONDARY REGION;
   ALTER DATABASE jwallet ADD REGION "ap-southeast-2";
   ALTER DATABASE jwallet SET PRIMARY REGION "ap-southeast-5";
   ALTER DATABASE jwallet DROP REGION "ap-southeast-1";
   ALTER DATABASE jwallet SET SECONDARY REGION "ap-southeast-2";
   ```

   Then run the statements that follow `SET SECONDARY REGION` in `db/regions.sql`, with the names of the new regions. Update the
   names in the file too.
3. Decommission the lost servers: `cockroach node decommission 1 2`, with their numbers from `cockroach node status`. In the first
   seconds after step 2 it may be refused; retry. It waits until all their data has been replicated, five minutes in the small
   test setup.
4. Only now does `db/regions_check.sql` work again, because it cannot query lost servers. Wait until both numbers are zero.

If the permanently lost region was not the primary one, leave `SET PRIMARY REGION` out, and `DROP SECONDARY REGION` too if it was
the third.
