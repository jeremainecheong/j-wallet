# The status page

`/status` is the public status page. It is mostly automatic.

## How the status is determined

The `status-check` schedule runs every minute. It probes our public endpoints (`STATUS_PROBES`), queries Alertmanager for active
alerts (`STATUS_ALERTMANAGER_URL`, optional) and sends both to core, which adds data from the money monitor's views: payments
without a result, payouts not sent, webhooks and emails that are delayed. The thresholds and the relevant alerts are in
`ruby/core/packs/status_page/app/services/status_page/readings.rb`.

- Two failed checks in a row mark a component as degraded and open an incident. Five successful ones close it.
- When core or the checks are down there is no new data, so after five minutes the page shows the status as unknown. It never
  shows "Everything is working" based on old data.
- Ledger alerts (`LedgerOutOfBalance` and similar) are never published automatically. Decide what to publish.

## During an incident

1. Ops console, **Status page**. "What the last check found" shows the reason for the current status.
2. Press **Write an update**. Describe the impact and what customers can do: "Paying by card fails. Paying from a balance works.
   Nobody is charged for a payment that failed." Do not include service names or unconfirmed causes.
3. From your first update the checks leave the incident to you. Close it yourself with **Over**.
4. Something the checks cannot see: **Announce something**. Planned work goes there too, a day ahead or more; it ends by
   itself at the time you set.

It needs the OPERATOR or ADMIN role, and every update is in the audit log.

## When the page is wrong

- "We cannot tell right now" while everything works: the schedule is not running. Look for `status-check` in Temporal and run it
  manually (see [Commands](README.md#commands)); `bin/schedules` in the orchestrator creates it if it is missing.
- A component that stays degraded: open **Status page** in the console and read the cause. An incident a person wrote in stays
  open until a person closes it.
