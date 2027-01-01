import Link from "next/link";
import { Figure, Figures, Headline, Stage } from "@/components/merchant/Stage";
import { Can } from "@/components/team/Can";
import { Button } from "@/components/ui/button";
import { BACK_DAYS, percent, sumGroups, type CustomerPage } from "@/lib/merchant/customers";
import { plural } from "@/lib/merchant/format";
import { cn } from "@/lib/utils";

const monthLabel = (iso: string, month: "short" | "long") => new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { month, timeZone: "UTC" });

// The one figure a shop can do most about: do people who came once come again?
export function FirstTimers({ page }: { page: Pick<CustomerPage, "first_visits" | "groups" | "lapsed_days"> }) {
  const { people, back, people_before, back_before, months, reminder_after_days } = page.first_visits;
  const begun = people > 0 || months.some((month) => month.people > 0);
  const most = Math.max(...months.map((month) => month.people), 1);
  // The newest month that everybody in it had the time to come back from.
  const newest = months.findLast((month) => month.settled && month.people > 0);
  return (
    <Stage aria-label="First-time customers who came back" data-testid="first-timers">
      {begun && (
        <div className="grid gap-x-14 gap-y-9 p-6 md:grid-cols-[minmax(0,1fr)_minmax(0,1.15fr)] md:items-start md:p-8">
          <Headline
            label="First-time customers who came back"
            value={people > 0 ? percent(back, people) : "Too soon"}
            note={
              <>
                {people > 0
                  ? `${back.toLocaleString("en-US")} of ${plural(people, "person", "people")} who first came 1 to 4 months ago were in again on another day within ${BACK_DAYS} days.`
                  : `Everybody gets ${BACK_DAYS} days to come back before they count here.`}
                {people > 0 && people_before > 0 && ` It was ${percent(back_before, people_before)} in the three months before.`}
              </>
            }
          />
          <ul className="grid grid-cols-6 items-end gap-2 sm:gap-3" aria-label="By the month of the first visit">
            {months.map((month, i) => (
              <li key={month.starts_on} className="min-w-0 text-center">
                <span className="sr-only">
                  {monthLabel(month.starts_on, "long")}: {month.back} of {plural(month.people, "person", "people")} came back{month.settled ? "" : " so far"}
                </span>
                <span aria-hidden="true" className="flex h-32 items-end md:h-40">
                  <span className="relative block w-full overflow-hidden rounded-lg bg-white/12" style={{ height: `${Math.max((month.people / most) * 100, 3)}%`, "--i": i } as React.CSSProperties}>
                    <span
                      className={cn("bar-up absolute inset-x-0 bottom-0 block", month === newest ? "bg-[#f7e8ae]" : month.settled ? "bg-[#c3cfe0]" : "bg-[#c3cfe0]/45")}
                      style={{ height: `${month.people ? (month.back / month.people) * 100 : 0}%` }}
                    />
                  </span>
                </span>
                <span aria-hidden="true" className="tabular big-text:hidden mt-2.5 block text-sm font-medium">
                  {month.back}/{month.people}
                </span>
                <span aria-hidden="true" className="text-vault-muted block overflow-x-auto text-xs big-text:text-[4.8vw]">
                  {monthLabel(month.starts_on, "short")}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}
      <Figures className={begun ? undefined : "border-t-0"}>
        <Figure label="Regulars" value={sumGroups(page.groups, "count", "regular").toLocaleString("en-US")} note="Four visits or more, and still coming" />
        <Figure label="Stopped coming" value={sumGroups(page.groups, "count", "lapsed").toLocaleString("en-US")} note={`No visit in ${page.lapsed_days} days`} />
        <Figure label="Agreed to hear from you" value={sumGroups(page.groups, "agreed").toLocaleString("en-US")} note="They say so after paying" />
      </Figures>
      {begun && (
        <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-3 border-t border-white/12 px-6 py-4 md:px-8">
          <p className="text-vault-muted text-sm text-pretty">
            {reminder_after_days
              ? `Whoever has not been back hears from you ${reminder_after_days} days after their first visit, if they agreed to it.`
              : "A few friendly words some days after the first visit can bring people back. Write them once."}
          </p>
          <Can permission="account.manage">
            <Button asChild size="sm" variant={reminder_after_days ? "vault" : "gold"}>
              <Link href="/dashboard/customers/messages/new?automatic=first">{reminder_after_days ? "Change" : "Write it"}</Link>
            </Button>
          </Can>
        </div>
      )}
    </Stage>
  );
}
