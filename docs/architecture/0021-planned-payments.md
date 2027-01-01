# 0021. Scheduled payments

Status: accepted (2026-12-29)

## Context

Buyers want rent to leave on the 1st and $50 to go to a pot every Friday. No user is present when such a payment runs, so nobody
can retry it, notice a duplicate, or decide what to do when the balance is too low.

## Decision

- **A schedule is a row, not a workflow.** `wallet.schedules` holds what to do and the next date. One Temporal schedule asks core
  every few minutes for what is due. Thousands of sleeping workflows would duplicate this state in a second place.
- **`schedule_runs` has one row for each date, keyed by schedule and date.** It is written in the transaction that moves the
  money, so a date cannot pay twice, whoever runs it and however often.
- **Dates are counted from the first one.** The 31st is the 28th in February and the 31st again in March.
- **Payments run at nine in the morning in the owner's time zone.** The time zone is stored with the schedule, so daylight saving
  time does not shift it.
- **It is an ordinary transfer or deposit.** Limits, blocks, identity checks and debts apply as if the owner had pressed Send.
  So does the [fraud check](0016-fraud-checks.md), each time: an account can be taken over after its owner made the plan. One that staff want
  to look at is tried again every hour, and goes once they approve it.
- **If the balance is too low, retry every hour for a day, then skip.** A salary may arrive at noon. After a day the date is
  skipped and never paid later, because the person may have paid another way by then. Three skipped dates in a row pause the
  schedule.
- **The owner is notified** the day before if the balance is too low, and once when a date is skipped.
- **After a long outage, past dates are skipped.** Paying a month of Fridays at once would be worse than skipping them.

## Consequences

- Money that a bank has yet to pay cannot be used, as with any transfer. The warning the day before counts the same way.
- Closing a pot stops the schedules that fund it.
- Changing the amount or note counts from the next date. Past dates keep what they were.
- Notes are private, like pot names: the staff database role cannot read them.
- In the shared demo visitors see planned payments but cannot make them, because one would run for the next visitor.
