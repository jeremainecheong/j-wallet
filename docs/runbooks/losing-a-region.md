# A region is lost, or comes back

For a database over three regions ([0035](../architecture/0035-losing-a-region-loses-nothing.md)). With servers in one place this page does not apply.

## While it is away

Nothing has to be done for payments to go on. Within about ten seconds the next region leads the ledger and the load balancer sends people there.

1. **Is only one region gone?** `cockroach node status`, asked in a region that works. With two gone, payments stop until one of them is back.
   Do not try to force it. Nobody has been told anything wrong, and the missing payments of a forced restart would be real.
2. **Is it lost or only cut off?** People who still reach a region that is cut off get no answer there, never a wrong one. If the load balancer
   goes on sending people there, take the region out by hand.
3. **Do not lose a second one.** Stop releases, migrations and upgrades. [`db/regions_check.sql`](../../db/regions_check.sql) answers with an error for as long as a server is away.
4. If Kafka, Temporal or Redis ran there, start them elsewhere ([stuck-money-work](stuck-money-work.md) says what then recovers by itself).

5. **Payments are slow, about half a second each?** Some leaders went to the deciding vote's region instead of the next in line. `led_from_afar` stays above 0 later on
   for the same reason. It corrects itself at the servers' next round (`COCKROACH_SCAN_INTERVAL`). To do it at once, with the number of a store in the right region:
   `ALTER RANGE RELOCATE LEASE TO 5 FOR SELECT range_id FROM [SHOW RANGES FROM DATABASE jwallet]`.

## When it comes back

Start its servers with the disks they had. They copy what they missed, the leaders return after a minute or two, and only then does core there say that
it is near (`near_data.changed` in its log) and people follow. Paying is slower in between, because the leaders move one after the other.

Run `db/regions_check.sql` until both numbers are 0. Before that another loss may stop payments.

## When it is not coming back

Practised with Singapore lost for good and Sydney in its place. Payments go on meanwhile.

1. Start two servers in the new region, `--locality=region=ap-southeast-2,zone=...`. `SHOW REGIONS FROM CLUSTER` has to list it.
2. Tell the database. The region that leads now becomes the primary one, and the new one the next in line:

   ```sql
   ALTER INDEX jwallet.integration.merchant_webhook_deliveries@merchant_webhook_deliveries_due CONFIGURE ZONE DISCARD;
   ALTER TABLE jwallet.reports.positions CONFIGURE ZONE DISCARD;
   ALTER DATABASE jwallet DROP SECONDARY REGION;
   ALTER DATABASE jwallet ADD REGION "ap-southeast-2";
   ALTER DATABASE jwallet SET PRIMARY REGION "ap-southeast-5";
   ALTER DATABASE jwallet DROP REGION "ap-southeast-1";
   ALTER DATABASE jwallet SET SECONDARY REGION "ap-southeast-2";
   ```

   Then what `db/regions.sql` does after `SET SECONDARY REGION`, with the names of the new regions. Change them in the file too.
3. Take the lost servers off the list: `cockroach node decommission 1 2`, with their numbers from `cockroach node status`. In the first seconds after step 2
   it may refuse; ask again. It waits until everything they held has been copied, five minutes in the small copy it was practised on.
4. Only now does `db/regions_check.sql` work again: it cannot ask servers that are gone. Wait for its two zeros.

If the region that is lost for good was not the primary one, leave `SET PRIMARY REGION` out, and `DROP SECONDARY REGION` too if it was the third.
