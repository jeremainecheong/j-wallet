import { describe, expect, it } from "vitest";
import { ago, describeEvent, deviceName, until } from "./format";
import { assignableRoles, mayManage } from "./roles";
import { can, pickTeam, safeNext } from "./team";
import type { Organisation, Profile } from "./types";

const org = (id: string, over: Partial<Organisation> = {}): Organisation => ({
  id,
  name: id,
  role: "support",
  permissions: ["payments.manage"],
  test_merchant: `${id}-test`,
  live_merchant: `${id}-live`,
  live_open: false,
  locations: null,
  ...over,
});
const profile = (...organisations: Organisation[]): Profile => ({ user: { id: "u", email: "a@b.co", name: "" }, organisations, invites: [] });

describe("pickTeam", () => {
  it("opens the remembered business", () => {
    const team = pickTeam(profile(org("a"), org("b")), "b-test");
    expect(team).toMatchObject({ merchantId: "b-test", mode: "test", organisation: { id: "b" } });
  });

  it("falls back to the first business when the remembered one is gone or missing", () => {
    expect(pickTeam(profile(org("a")), "z-test")?.merchantId).toBe("a-test");
    expect(pickTeam(profile(org("a")), null)?.merchantId).toBe("a-test");
  });

  it("opens live only when live payments are open", () => {
    expect(pickTeam(profile(org("a")), "a-live")).toMatchObject({ merchantId: "a-test", mode: "test" });
    expect(pickTeam(profile(org("a", { live_open: true })), "a-live")).toMatchObject({ merchantId: "a-live", mode: "live" });
  });

  it("is null without a business", () => {
    expect(pickTeam(profile(), "a-test")).toBeNull();
  });
});

it("checks permissions of the open business only", () => {
  const team = pickTeam(profile(org("a", { permissions: [] }), org("b", { permissions: ["team.manage"] })), "a-test")!;
  expect(can(team, "team.manage")).toBe(false);
});

describe("safeNext", () => {
  it("keeps dashboard pages", () => {
    expect(safeNext("/dashboard/orders/0b9f-1")).toBe("/dashboard/orders/0b9f-1");
  });

  it("keeps the till", () => {
    expect(safeNext("/till/sales")).toBe("/till/sales");
  });

  it.each([null, "", "//evil.test", "https://evil.test", "/dashboard//evil.test", "/dashboard/../wallet", "/dashboardx", "/tills", "/dashboard?x=//e"])(
    "refuses %s",
    (next) => expect(safeNext(next)).toBe("/dashboard"),
  );
});

describe("roles", () => {
  it("keeps owners to owners", () => {
    expect(assignableRoles("admin").map((r) => r.value)).not.toContain("owner");
    expect(assignableRoles("owner").map((r) => r.value)).toContain("owner");
    expect(mayManage("admin", "owner")).toBe(false);
    expect(mayManage("admin", "admin")).toBe(true);
  });
});

describe("format", () => {
  it("reads times the way people say them", () => {
    const now = 1_800_000_000;
    expect(ago(null, now)).toBe("Never");
    expect(ago(now - 30, now)).toBe("Just now");
    expect(ago(now - 3600, now)).toBe("1 hour ago");
    expect(ago(now - 3 * 86400, now)).toBe("3 days ago");
    expect(until(now + 7 * 86400, now)).toBe("in 7 days");
    expect(until(now + 3600, now)).toBe("in 1 hour");
  });

  it("names devices", () => {
    expect(deviceName("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36")).toBe(
      "Chrome on Mac",
    );
    expect(deviceName("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) Version/18.0 Mobile/15E148 Safari/604.1")).toBe("Safari on iPhone");
    expect(deviceName("")).toBe("Unknown device");
  });

  it("describes history", () => {
    const event = (action: string, target = "", detail = {}) => describeEvent({ action, target, detail });
    expect(event("member.role_changed", "kim@x.co", { from: "VIEWER", to: "ADMIN" })).toBe("changed kim@x.co from viewer to admin");
    expect(event("api_key.rolled", "Website", { grace_seconds: 86400 })).toBe("replaced the key Website; the old one kept working for 1 day");
    expect(event("api_key.rolled", "Website", { grace_seconds: 0 })).toBe("replaced the key Website and stopped the old one");
    expect(event("order.created", "12345678-aaaa-bbbb")).toBe("created order 12345678…");
    expect(event("plan.changed")).toBe("plan changed");
  });
});
