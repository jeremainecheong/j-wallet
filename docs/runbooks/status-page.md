# The status page

`/status` is what anyone can read about how jwallet is doing. It mostly runs itself.

## How it decides

The `status-check` schedule runs every minute. It knocks on our front doors (`STATUS_PROBES`), asks the alert manager
what is firing (`STATUS_ALERTMANAGER_URL`, optional) and hands both to core, which adds what the money monitor's views
say: payments without an answer, payouts not sent, webhooks and emails falling behind. The limits and the alerts it
listens to are in `ruby/core/packs/status_page/app/services/status_page/readings.rb`.

- Two bad checks in a row show a part as in trouble and open an incident. Five good ones close it.
- When core or the checks are down there is nothing new to show, so after five minutes the page says it cannot tell.
  It never stays "Everything is working" on an old answer.
- Alerts about the books (`LedgerOutOfBalance` and the like) never reach the page by themselves. Decide what to say.

## During an incident

1. Ops console, **Status page**. "What the last check found" says why the page shows what it shows.
2. Press **Write an update**. Say what people notice and what they can do: "Paying by card fails. Paying from a balance
   works. Nobody is charged for a payment that failed." No service names, no guesses about the cause.
3. From your first update the checks leave the incident to you. Close it yourself with **Over**.
4. Something the checks cannot see: **Announce something**. Planned work goes there too, a day ahead or more; it ends by
   itself at the time you set.

It needs the OPERATOR or ADMIN role, and every update is in the audit log.

## When the page itself is wrong

- "We cannot tell right now" while everything works: the schedule is not running. Look for `status-check` in Temporal and
  run it by hand (see [Commands](README.md#commands)); `bin/schedules` in the orchestrator creates it if it is missing.
- A part stuck in trouble: open **Status page** in the console and read the cause. An incident a person wrote in stays
  open until a person closes it.
