import { StatusBadge } from "@/components/StatusBadge";
import { type Bar, bars, LEVELS, type Level, type Part, PARTS, partName, uptime } from "@/lib/status";
import { cn } from "@/lib/utils";

const TONES: Record<Level, string> = { OPERATIONAL: "completed", DEGRADED: "pending", OUTAGE: "failed", MAINTENANCE: "authorized" };

export function LevelBadge({ level, onVault }: { level: Level; onVault?: boolean }) {
  return <StatusBadge status={TONES[level]} label={LEVELS[level]} onVault={onVault} />;
}

const BAR: Record<Bar["level"], string> = {
  OPERATIONAL: "bg-primary/85",
  DEGRADED: "bg-warning",
  OUTAGE: "bg-destructive",
  MAINTENANCE: "bg-primary/85",
  UNKNOWN: "bg-border",
};

/** known: whether the page can say how things are at this moment. */
export function Parts({ parts, now, known }: { parts: Part[]; now: number; known: boolean }) {
  return (
    <ul className="divide-y">
      {parts.map((part) => {
        const days = bars(part.days, now);
        const share = uptime(part.days);
        const rough = days.filter((day) => day.level === "OUTAGE" || day.level === "DEGRADED");
        return (
          <li key={part.name} className="py-7 first:pt-0 md:py-8">
            <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-2">
              <div className="min-w-0">
                <h3 className="text-lg font-semibold tracking-tight">{partName(part.name)}</h3>
                <p className="text-muted-foreground text-pretty">{PARTS[part.name]?.about}</p>
              </div>
              {known && <LevelBadge level={part.level} />}
            </div>
            <div aria-hidden className="mt-4 flex h-9 gap-px sm:gap-[3px]">
              {days.map((day) => (
                <span key={day.day} title={`${dayName(day.day)}: ${day.words}`} className={cn("min-w-0 flex-1 rounded-[2px] sm:rounded-full", BAR[day.level])} />
              ))}
            </div>
            <div className="text-muted-foreground mt-2.5 flex flex-wrap justify-between gap-x-6 text-sm">
              <span>Last 90 days</span>
              <span className="tabular">{share ? `${share} up${rough.length ? `, trouble on ${rough.length} ${rough.length === 1 ? "day" : "days"}` : ""}` : "Not measured yet"}</span>
            </div>
          </li>
        );
      })}
    </ul>
  );
}

const dayName = (day: string) => new Date(`${day}T00:00:00Z`).toLocaleDateString("en-US", { month: "long", day: "numeric", timeZone: "UTC" });
