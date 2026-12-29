// What the public status page shows (edge_api GET /status), and the words for it.

export type Level = "OPERATIONAL" | "DEGRADED" | "OUTAGE" | "MAINTENANCE";
export type Part = { name: string; level: Level; since: string | null; days: Day[] };
/** Date in UTC, then seconds fine, slow and down. */
export type Day = [string, number, number, number];
export type IncidentUpdate = { id: string; stage: string; body: string; at: string };
export type Incident = {
  id: string;
  kind: "INCIDENT" | "MAINTENANCE";
  title: string;
  level: Level;
  stage: string;
  components: string[];
  automatic: boolean;
  starts_at: string;
  ends_at: string | null;
  resolved_at: string | null;
  updates: IncidentUpdate[];
};
export type Status = { stale: boolean; checked_at: string | null; components: Part[]; open: Incident[]; past: Incident[] };

export const PARTS: Record<string, { name: string; about: string }> = {
  payments: { name: "Payments", about: "Paying a shop by card or from a balance" },
  wallets: { name: "Wallets", about: "Balances, sending and requesting money" },
  topups: { name: "Adding money", about: "Top-ups from a card or a bank" },
  payouts: { name: "Payouts", about: "Money on its way to a shop's bank" },
  dashboard: { name: "Dashboard and till", about: "Where shops work" },
  developers: { name: "API and webhooks", about: "For shops with their own systems" },
  emails: { name: "Emails", about: "Receipts, codes and notices" },
};
export const partName = (name: string) => PARTS[name]?.name ?? name;

export const LEVELS: Record<Level, string> = { OPERATIONAL: "Working", DEGRADED: "Slow", OUTAGE: "Not working", MAINTENANCE: "Planned work" };

export const STAGES: Record<string, string> = {
  INVESTIGATING: "Looking into it",
  IDENTIFIED: "Found the cause",
  MONITORING: "Watching the fix",
  RESOLVED: "Over",
  SCHEDULED: "Planned",
  COMPLETED: "Done",
};

// The checks run every minute. An answer older than this says nothing about now.
const TOO_OLD_MS = 5 * 60_000;
const DAY_MS = 86_400_000;

export type Verdict = "unknown" | "fine" | "maintenance" | "slow" | "down";

// Never "fine" unless something checked a moment ago and found it so.
export function verdict(status: Status | null, now: number): Verdict {
  if (!status || status.stale || !status.checked_at || now - Date.parse(status.checked_at) > TOO_OLD_MS) return "unknown";
  const levels = status.components.map((part) => part.level);
  if (levels.includes("OUTAGE")) return "down";
  if (levels.includes("DEGRADED")) return "slow";
  return levels.includes("MAINTENANCE") ? "maintenance" : "fine";
}

export function headline(status: Status | null, now: number): string {
  const state = verdict(status, now);
  if (state === "unknown") return "We cannot tell right now.";
  if (state === "fine") return "Everything is working.";
  const level = { down: "OUTAGE", slow: "DEGRADED", maintenance: "MAINTENANCE" }[state];
  const names = status!.components.filter((part) => part.level === level).map((part) => partName(part.name));
  const end = { down: "not working.", slow: "slow.", maintenance: "being worked on." }[state];
  if (names.length === status!.components.length) return state === "down" ? "jwallet is down." : `jwallet is ${end}`;
  if (names.length > 2) return `${names.length} parts of jwallet are ${end}`;
  // One name can be a plural too, so it goes in front of a colon.
  return `${names.join(" and ")}: ${end}`;
}

export type Bar = { day: string; level: Level | "UNKNOWN"; words: string };

// One bar a day, oldest first, ending today. Days nobody measured are there too, and say so.
export function bars(days: Day[], now: number, count = 90): Bar[] {
  const known = new Map(days.map((day) => [day[0], day]));
  return Array.from({ length: count }, (_, index) => {
    const day = new Date(now - (count - 1 - index) * DAY_MS).toISOString().slice(0, 10);
    const [, fine, slow, down] = known.get(day) ?? [day, 0, 0, 0];
    if (fine + slow + down === 0) return { day, level: "UNKNOWN", words: "Not measured" };
    const trouble = [down > 0 && `not working for ${duration(down)}`, slow > 0 && `slow for ${duration(slow)}`].filter(Boolean).join(", ");
    return { day, level: down > 0 ? "OUTAGE" : slow > 0 ? "DEGRADED" : "OPERATIONAL", words: trouble ? trouble[0].toUpperCase() + trouble.slice(1) : "No trouble" };
  });
}

// Share of the time we measured that it was not down, or null when nothing was
// measured. Cut off, not rounded up: 100% means not one second.
export function uptime(days: Day[]): string | null {
  const measured = days.reduce((sum, [, fine, slow, down]) => sum + fine + slow + down, 0);
  if (measured === 0) return null;
  const down = days.reduce((sum, day) => sum + day[3], 0);
  if (down === 0) return "100%";
  return `${(Math.floor((1 - down / measured) * 10_000) / 100).toFixed(2)}%`;
}

export function duration(seconds: number): string {
  if (seconds < 60) return "under a minute";
  const minutes = Math.round(seconds / 60);
  if (minutes < 60) return `${minutes} min`;
  const hours = Math.floor(minutes / 60);
  const rest = minutes % 60;
  if (hours < 48) return rest ? `${hours} h ${rest} min` : `${hours} h`;
  return `${Math.floor(hours / 24)} days`;
}

// "Down for 40 min", for an incident that is over.
export function lasted(incident: Incident): string | null {
  if (!incident.resolved_at) return null;
  return `Lasted ${duration((Date.parse(incident.resolved_at) - Date.parse(incident.starts_at)) / 1000)}`;
}

const escapeXml = (text: string) => text.replace(/[<>&'"]/g, (sign) => `&#${sign.charCodeAt(0)};`).replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/g, "");

// Atom, one entry per incident, newest change first. Readers show an entry again when it is updated.
export function atom(status: Status, page: string): string {
  const incidents = [...status.open, ...status.past].filter((incident) => incident.updates.length > 0);
  incidents.sort((a, b) => b.updates[0].at.localeCompare(a.updates[0].at));
  const entries = incidents.slice(0, 50).map((incident) => {
    const story = incident.updates.map((update) => `${update.at.slice(0, 16).replace("T", " ")} UTC. ${STAGES[update.stage] ?? update.stage}: ${update.body}`).join("\n\n");
    return `<entry><id>urn:uuid:${incident.id}</id><title>${escapeXml(incident.title)}</title><updated>${incident.updates[0].at}</updated><published>${incident.updates.at(-1)!.at}</published><link href="${escapeXml(`${page}#${incident.id}`)}"/><content type="text">${escapeXml(story)}</content></entry>`;
  });
  const updated = incidents[0]?.updates[0].at ?? status.checked_at ?? new Date(0).toISOString();
  return `<?xml version="1.0" encoding="utf-8"?>\n<feed xmlns="http://www.w3.org/2005/Atom"><id>${escapeXml(page)}</id><title>jwallet status</title><updated>${updated}</updated><author><name>jwallet</name></author><link rel="self" href="${escapeXml(`${page}/feed.xml`)}"/><link href="${escapeXml(page)}"/>${entries.join("")}</feed>\n`;
}
