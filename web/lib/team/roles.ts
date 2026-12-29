import type { Role } from "./types";

export const ROLES: { value: Role; label: string; description: string }[] = [
  { value: "owner", label: "Owner", description: "Everything, including other owners." },
  { value: "admin", label: "Admin", description: "Everything except owners: team, billing, payouts, settings, payments." },
  { value: "developer", label: "Developer", description: "API keys, webhooks and payments." },
  { value: "support", label: "Support", description: "Orders, refunds and disputes." },
  { value: "viewer", label: "Viewer", description: "Sees everything, changes nothing." },
  { value: "cashier", label: "Cashier", description: "Takes payments at the till. Sees nothing else." },
];

export const roleLabel = (role: Role) => ROLES.find((r) => r.value === role)?.label ?? role;

// Only owners may make, change or remove owners.
export const assignableRoles = (actor: Role) => ROLES.filter((r) => r.value !== "owner" || actor === "owner");
export const mayManage = (actor: Role, target: Role) => target !== "owner" || actor === "owner";
