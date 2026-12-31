import type { Role } from "./types";

export const ROLES: { value: Role; label: string; description: string }[] = [
  { value: "owner", label: "Owner", description: "Everything, including other owners." },
  { value: "admin", label: "Admin", description: "Everything except owners: team, billing, payouts, settings, payments." },
  { value: "developer", label: "Developer", description: "API keys, webhooks and payments." },
  { value: "support", label: "Support", description: "Orders, refunds, disputes and customers." },
  { value: "viewer", label: "Viewer", description: "Sees everything, changes nothing." },
  { value: "manager", label: "Manager", description: "Runs the tills: staff, hours, day totals and refunds of what they sold." },
  { value: "cashier", label: "Cashier", description: "Takes payments at the till. Sees nothing else." },
];

export const roleLabel = (role: Role) => ROLES.find((r) => r.value === role)?.label ?? role;

// The others see the whole business, so a location would not hold them back.
export const worksAtLocations = (role: Role) => role === "manager" || role === "cashier";

// "Harbour, Mill Lane", or null when there is nothing to say about where they work.
export function placesText(someone: { role: Role; locations?: string[] | null }, locations: { id: string; name: string }[]): string | null {
  if (!worksAtLocations(someone.role) || (!someone.locations && locations.length === 0)) return null;
  if (!someone.locations) return "Every location";
  return locations.filter(({ id }) => someone.locations!.includes(id)).map(({ name }) => name).join(", ") || "Their location has closed";
}

// Making, changing or removing an owner takes a permission of its own, owners.manage.
export const assignableRoles = (managesOwners: boolean) => ROLES.filter((r) => r.value !== "owner" || managesOwners);
export const mayManage = (managesOwners: boolean, target: Role) => target !== "owner" || managesOwners;
