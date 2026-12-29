# 0017. A planned payment pays each date once, and is never late

Status: accepted (2026-12-29)

## Context

Buyers want rent to leave on the 1st and $50 to go to a pot every Friday. Nobody is there when it happens, so nobody can
press again, notice a copy, or choose what to do when the balance is short.

## Decision

- **A schedule is a row, not a workflow.** `wallet.schedules` holds what to do and the next date. One Temporal schedule
  asks core every few minutes for what is due. Thousands of sleeping workflows would say the same thing in a second place.
- **`schedule_runs` has one row for each date, keyed by schedule and date.** It is written in the transaction that moves the
  money, so a date cannot pay twice, whoever runs it and however often.
- **Dates are counted from the first one.** The 31st is the 28th in February and the 31st again in March.
- **Nine in the morning where the owner lives.** The time zone is kept with the schedule, so summer time does not move it.
- **It is an ordinary transfer or deposit.** Limits, blocks, identity checks and debts apply as if the owner had pressed Send.
  So does the [fraud check](0016-fraud-checks.md), each time: an account can be taken over after its owner made the plan. One that staff want
  to look at is tried again every hour, and goes once they approve it.
- **Short means try again every hour for a day, then miss it.** Pay may land at noon. After a day the date is missed and never
  paid later, because by then the person may have paid some other way. Three missed in a row pause the schedule.
- **The owner hears before and after.** The day before, if money is short, and once when a date is missed.
- **If nothing ran for days, dates that passed are let go.** Paying a month of Fridays at once would be worse than missing them.

## Consequences

- Money that a bank has yet to pay cannot be used, as with any transfer. The warning the day before counts the same way.
- Closing a pot stops the plans that filled it.
- Changing the amount or note counts from the next date. Past dates keep what they were.
- Notes are private, like pot names: the staff database role cannot read them.
- In the shared demo visitors see planned payments but cannot make them, because one would run for the next visitor.
