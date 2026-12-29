import { describe, expect, it } from "vitest";
import { dayName, fromField, inline, minutesUntil, moment, openText, toField, weekLines } from "./times";

const NY = "America/New_York";
const NOW = "2027-01-06T15:00:00Z"; // Wednesday, 10 AM in New York

describe("times on the shop's clock", () => {
  it("names days by how far off they are", () => {
    expect(["2027-01-06", "2027-01-07", "2027-01-09", "2027-01-13", "2027-01-05"].map((day) => dayName(day, "2027-01-06"))).toEqual(["Today", "Tomorrow", "Saturday", "Wed, Jan 13", "Tue, Jan 5"]);
  });

  it("uses the shop's day, not the customer's", () => {
    // Already Thursday in London, still Wednesday evening at the shop.
    expect(moment("2027-01-07T02:30:00Z", NY, NOW)).toBe("9:30 PM");
    expect(moment("2027-01-07T15:30:00Z", NY, NOW)).toBe("Tomorrow, 10:30 AM");
  });

  it("counts minutes up, so it never promises too soon", () => {
    expect(minutesUntil("2027-01-06T15:00:01Z", NOW)).toBe(1);
    expect(minutesUntil("2027-01-06T14:58:00Z", NOW)).toBe(-2);
  });

  it("says whether the doors are open", () => {
    const shut = { pausedUntil: null, closesAt: null, opensAt: null, timeZone: NY };
    expect(openText(shut, NOW)).toBe("Closed");
    expect(openText({ ...shut, closesAt: "2027-01-06T22:00:00Z" }, NOW)).toBe("Open until 5:00 PM");
    expect(openText({ ...shut, opensAt: "2027-01-07T13:00:00Z" }, NOW)).toBe("Closed. Opens tomorrow, 8:00 AM");
    expect(openText({ ...shut, opensAt: "2027-01-08T13:00:00Z" }, NOW)).toBe("Closed. Opens Friday, 8:00 AM");
    expect(openText({ ...shut, pausedUntil: "2027-01-06T15:30:00Z", closesAt: "2027-01-06T22:00:00Z" }, NOW)).toBe("Not taking new orders until 10:30 AM");
  });

  it("lowers only the words that need it", () => {
    expect([inline("Tomorrow, 8:00 AM"), inline("Friday")]).toEqual(["tomorrow, 8:00 AM", "Friday"]);
  });

  it("puts days with the same hours on one line", () => {
    const day = (name: string, opens = 480, closes = 1020) => ({ day: name, opens, closes }) as never;
    expect(weekLines([day("mon"), day("tue"), day("wed"), day("fri"), day("sat", 540, 720), day("sat", 780, 1440)])).toEqual([
      { days: "Monday to Wednesday", times: "8:00 AM to 5:00 PM" },
      { days: "Thursday", times: "Closed" },
      { days: "Friday", times: "8:00 AM to 5:00 PM" },
      { days: "Saturday", times: "9:00 AM to 12:00 PM, 1:00 PM to 12:00 AM" },
      { days: "Sunday", times: "Closed" },
    ]);
    expect(weekLines(["mon", "tue", "wed", "thu", "fri", "sat", "sun"].map((name) => day(name)))).toHaveLength(1);
  });

  it("reads time fields back, with midnight as the end of a day", () => {
    expect([fromField("08:30"), fromField("00:00"), fromField("00:00", true), fromField("24:00"), fromField("")]).toEqual([510, 0, 1440, null, null]);
    expect([toField(510), toField(1440)]).toEqual(["08:30", "00:00"]);
  });
});
