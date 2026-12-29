import { Time } from "@/components/Time";
import { ChevronDownIcon } from "@/components/icons";
import { type Incident, lasted, partName, STAGES } from "@/lib/status";
import { LevelBadge } from "./Parts";

export const seconds = (iso: string | null) => (iso ? Date.parse(iso) / 1000 : null);

const covers = (incident: Incident) => incident.components.map(partName).join(", ");

/** The whole story, newest first. */
export function Story({ incident }: { incident: Incident }) {
  return (
    <ol className="space-y-5">
      {incident.updates.map((update) => (
        <li key={update.id} className="grid gap-x-6 gap-y-1 sm:grid-cols-[9rem_1fr]">
          <div className="text-sm">
            <p className="font-medium">{STAGES[update.stage] ?? update.stage}</p>
            <Time at={seconds(update.at)} className="text-muted-foreground text-xs" />
          </div>
          <p className="max-w-prose text-pretty whitespace-pre-line">{update.body}</p>
        </li>
      ))}
    </ol>
  );
}

/** Something that is going on, or planned. */
export function OpenIncident({ incident, children }: { incident: Incident; children?: React.ReactNode }) {
  const planned = incident.kind === "MAINTENANCE";
  return (
    <article id={incident.id} aria-labelledby={`${incident.id}-title`} className="surface scroll-mt-6 p-6 md:p-8">
      <div className="flex flex-wrap items-start justify-between gap-3">
        <h3 id={`${incident.id}-title`} className="font-display text-2xl text-balance">
          {incident.title}
        </h3>
        <LevelBadge level={planned ? "MAINTENANCE" : incident.level} />
      </div>
      <p className="text-muted-foreground mt-2 text-sm">
        {covers(incident)}.{" "}
        {planned ? (
          <>
            From <Time at={seconds(incident.starts_at)} /> to <Time at={seconds(incident.ends_at)} />
          </>
        ) : (
          <>
            Since <Time at={seconds(incident.starts_at)} />
          </>
        )}
      </p>
      <div className="mt-6">
        <Story incident={incident} />
      </div>
      {children}
    </article>
  );
}

export function PastIncidents({ incidents }: { incidents: Incident[] }) {
  return (
    <ul className="divide-y border-y">
      {incidents.map((incident) => (
        <li key={incident.id} id={incident.id} className="scroll-mt-6">
          <details className="group">
            <summary className="flex cursor-pointer list-none items-center gap-4 py-5 [&::-webkit-details-marker]:hidden">
              <span className="min-w-0 flex-1">
                <span className="block font-semibold text-pretty">{incident.title}</span>
                <span className="text-muted-foreground block text-sm">
                  <Time at={seconds(incident.starts_at)} day />. {lasted(incident)}. {covers(incident)}
                </span>
              </span>
              <ChevronDownIcon className="size-5 shrink-0 transition-transform group-open:rotate-180" />
            </summary>
            <div className="pb-7">
              <Story incident={incident} />
            </div>
          </details>
        </li>
      ))}
    </ul>
  );
}
