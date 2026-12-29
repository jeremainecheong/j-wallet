import "server-only";
import { currentTeam, teamApi } from "@/lib/team/api";
import type { Hours, PersonReport, Shift } from "./hours";

export type HoursQuery = { from: string; to: string; location: string };

// The days asked for in an address, or null when they are not whole seconds.
export function hoursQuery(url: string): HoursQuery | null {
  const asked = new URL(url).searchParams;
  const [from, to, location] = ["from", "to", "location"].map((name) => asked.get(name) ?? "");
  return /^\d{1,11}$/.test(from) && /^\d{1,11}$/.test(to) && /^[\w-]{0,64}$/.test(location) ? { from, to, location } : null;
}

const read = async <T>(what: "staff_report" | "shifts", query: HoursQuery): Promise<T[]> => {
  const { organisation, merchantId } = await currentTeam();
  return (await teamApi<{ data: T[] }>(`/app/organisations/${organisation.id}/${what}?${new URLSearchParams({ ...query, merchant_id: merchantId })}`)).data;
};

export const readPeople = (query: HoursQuery) => read<PersonReport>("staff_report", query);

export async function readHours(query: HoursQuery): Promise<Hours> {
  const [people, shifts] = await Promise.all([readPeople(query), read<Shift>("shifts", query)]);
  return { people, shifts };
}
