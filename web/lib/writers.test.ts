import { afterEach, describe, expect, it } from "vitest";
import { amountWriter, writeDate } from "./writers";

const zone = process.env.TZ;
afterEach(() => {
  process.env.TZ = zone;
});

describe("writers", () => {
  it("makes one for each currency and keeps it", () => {
    expect(amountWriter("USD")).toBe(amountWriter("USD"));
    expect(amountWriter("JPY").digits).toBe(0);
    expect(amountWriter("USD").digits).toBe(2);
    expect(amountWriter("USD", "en-US", "code").write.format(5)).toMatch(/^USD\s5\.00$/);
    expect(amountWriter("USD").write.format(5)).toBe("$5.00");
  });

  it("goes by the clock of the country the device is in now", () => {
    const at = new Date("2027-01-02T04:00:00Z");
    const hour = { hour: "numeric", minute: "2-digit" } as const;
    process.env.TZ = "Asia/Singapore";
    expect(writeDate(at, "en-US", hour)).toBe("12:00 PM");
    process.env.TZ = "Asia/Tokyo";
    expect(writeDate(at, "en-US", hour)).toBe("1:00 PM");
    expect(writeDate(at, "en-US", { ...hour, timeZone: "UTC" })).toBe("4:00 AM");
  });
});
