import { expect, it } from "vitest";
import { mayChange } from "@/lib/merchant/staff";
import { describeEvent } from "./format";
import { placesText, roleLine } from "./roles";
import type { Team } from "./team";
import type { Permission } from "./types";

const locations = [
  { id: "h", name: "Harbour" },
  { id: "m", name: "Mill Lane" },
];

it("says where somebody works, only for those a location can hold back", () => {
  expect(placesText({ role: "manager", locations: ["m"] }, locations)).toBe("Mill Lane");
  expect(placesText({ role: "cashier", locations: null }, locations)).toBe("Every location");
  expect(placesText({ role: "cashier", locations: ["gone"] }, locations)).toBe("Their location has closed");
  expect(placesText({ role: "cashier", locations: null }, [])).toBeNull();
  expect(placesText({ role: "admin", locations: null }, locations)).toBeNull();
  expect(roleLine({ role: "manager", locations: ["h", "m"] }, locations)).toBe("Manager, Harbour, Mill Lane");
  expect(roleLine({ role: "cashier", locations: null }, locations)).toBe("Cashier, every location");
  expect(roleLine({ role: "admin", locations: null }, locations)).toBe("Admin");
});

it("lets a manager change only people who work nowhere else", () => {
  const team = (permissions: Permission[], own: string[] | null) => ({ organisation: { permissions, locations: own } }) as Team;
  const person = (...at: string[]) => ({ id: "p", name: "Wren", locations: at, locked: false });
  const manager = team(["till.sell", "location.run"], ["h"]);
  expect([person("h"), person("h", "m"), person()].map((one) => mayChange(manager, one))).toEqual([true, false, false]);
  expect(mayChange(team(["location.run"], null), person())).toBe(true);
  expect(mayChange(team(["team.manage"], null), person("m"))).toBe(true);
  expect(mayChange(team(["till.sell"], ["h"]), person("h"))).toBe(false);
});

it("tells the team's history where", () => {
  const event = (action: string, detail: Record<string, unknown>) => describeEvent({ action, target: "kim@shop.example", detail });
  expect(event("member.invited", { role: "MANAGER", locations: ["Harbour"] })).toBe("invited kim@shop.example as manager at Harbour");
  expect(event("member.locations_changed", { locations: ["Harbour", "Mill Lane"] })).toBe("keeps kim@shop.example to Harbour, Mill Lane");
  expect(event("member.locations_changed", { locations: null })).toBe("lets kim@shop.example work at every location");
});
