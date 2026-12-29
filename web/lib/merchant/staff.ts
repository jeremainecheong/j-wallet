// Someone who stands at the shop's tills, as the dashboard's API returns them. No locations means all of them.
export type StaffMember = { id: string; name: string; locations: string[]; locked: boolean };
// How the shop keeps hours. Tips can be shared only when it does.
export type StaffRules = { clock: boolean; share_tips: boolean };

export const worksAt = (person: StaffMember, locations: { id: string; name: string }[]): string => {
  const names = locations.filter(({ id }) => person.locations.includes(id)).map(({ name }) => name);
  if (person.locations.length === 0) return "Everywhere";
  return names.join(", ") || "Their location has closed";
};

export const newPin = () => String(crypto.getRandomValues(new Uint32Array(1))[0] % 10_000).padStart(4, "0");
