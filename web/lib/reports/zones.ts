// "America/New_York" as a person says it.
export const placeName = (zone: string) => (zone === "UTC" ? "UTC" : zone.split("/").pop()!.replaceAll("_", " "));

// Every clock in the world by its part of it, each with how far it is from UTC now: "New York (GMT-5)".
export function zoneGroups(now: Date): { region: string; zones: { id: string; label: string }[] }[] {
  const groups = Map.groupBy(Intl.supportedValuesOf("timeZone").filter((zone) => zone.includes("/")), (zone) => zone.split("/")[0]);
  return [...groups]
    .map(([region, zones]) => ({ region, zones: zones.map((id) => ({ id, label: `${placeName(id)} (${offset(id, now)})` })).sort((a, b) => a.label.localeCompare(b.label)) }))
    .sort((a, b) => a.region.localeCompare(b.region));
}

const offset = (timeZone: string, now: Date) => new Intl.DateTimeFormat("en-US", { timeZone, timeZoneName: "shortOffset" }).formatToParts(now).find((part) => part.type === "timeZoneName")!.value;
