import Link from "next/link";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { BACK_DAYS, percent, plural, type FirstVisits } from "@/lib/merchant/customers";

const monthLabel = (iso: string, month: "short" | "long") => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month, timeZone: "UTC" });

// The one figure a shop can do most about: do people who came once come again?
export function FirstTimers({ visits }: { visits: FirstVisits }) {
  const { people, back, people_before, back_before, months, reminder_after_days } = visits;
  if (months.every((month) => month.people === 0) && people === 0) return null;
  const most = Math.max(...months.map((month) => month.people), 1);
  return (
    <section aria-labelledby="first-timers" className="surface rise-in overflow-hidden" style={{ "--i": 1 } as React.CSSProperties} data-testid="first-timers">
      <div className="grid gap-8 p-6 md:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] md:p-8">
        <div>
          <h2 id="first-timers" className="text-muted-foreground text-sm">
            First-time customers who came back
          </h2>
          <p className="tabular big-text:text-[12vw] mt-2 text-[2.6rem] leading-none font-semibold tracking-tight md:text-[3.4rem]">{people > 0 ? percent(back, people) : "Too soon"}</p>
          <p className="text-muted-foreground mt-3 text-sm text-pretty">
            {people > 0
              ? `${back.toLocaleString("en-US")} of ${plural(people, "person", "people")} who first came 1 to 4 months ago were in again on another day within ${BACK_DAYS} days.`
              : `Everybody gets ${BACK_DAYS} days to come back before they count here.`}
            {people > 0 && people_before > 0 && ` It was ${percent(back_before, people_before)} in the three months before.`}
          </p>
        </div>
        <ul className="grid grid-cols-6 items-end gap-2 sm:gap-4" aria-label="By the month of the first visit">
          {months.map((month) => (
            <li key={month.starts_on} className="min-w-0 text-center">
              <span className="sr-only">
                {monthLabel(month.starts_on, "long")}: {month.back} of {plural(month.people, "person", "people")} came back{month.settled ? "" : " so far"}
              </span>
              <span aria-hidden="true" className="flex h-28 items-end">
                <span className="bg-foreground/10 relative block w-full overflow-hidden rounded-lg" style={{ height: `${Math.max((month.people / most) * 100, 3)}%` }}>
                  <span
                    className={month.settled ? "bg-foreground absolute inset-x-0 bottom-0 block" : "bg-foreground/45 absolute inset-x-0 bottom-0 block"}
                    style={{ height: `${month.people ? (month.back / month.people) * 100 : 0}%` }}
                  />
                </span>
              </span>
              <span aria-hidden="true" className="tabular big-text:hidden mt-2 block text-xs font-medium">
                {month.back}/{month.people}
              </span>
              <span aria-hidden="true" className="text-muted-foreground block overflow-x-auto text-xs">
                {monthLabel(month.starts_on, "short")}
              </span>
            </li>
          ))}
        </ul>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 border-t px-6 py-4 md:px-8">
        <p className="text-sm text-pretty">
          {reminder_after_days
            ? `Whoever has not been back hears from you ${reminder_after_days} days after their first visit, if they agreed to it.`
            : "A few friendly words some days after the first visit can bring people back. Write them once."}
        </p>
        <Can permission="account.manage">
          <Button asChild size="sm" variant={reminder_after_days ? "outline" : "default"}>
            <Link href="/dashboard/customers/messages/new?automatic=first">{reminder_after_days ? "Change" : "Write it"}</Link>
          </Button>
        </Can>
      </div>
    </section>
  );
}
