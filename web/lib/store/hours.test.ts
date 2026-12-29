import { describe, expect, it } from "vitest";
import { nextStretch, readWeek, toWeek } from "./hours";

const week = (part: object) => JSON.stringify({ mon: [], tue: [], wed: [], thu: [], fri: [], sat: [], sun: [], ...part });

describe("opening hours in the form", () => {
  it("goes to fields and back", () => {
    const hours = [
      { day: "mon", opens: 480, closes: 720 },
      { day: "mon", opens: 780, closes: 1440 },
      { day: "sun", opens: 600, closes: 900 },
    ] as never;
    expect(readWeek(JSON.stringify(toWeek(hours)))).toEqual({ hours });
  });

  it("puts a day in order", () => {
    expect(readWeek(week({ tue: [{ opens: "13:00", closes: "17:00" }, { opens: "08:00", closes: "12:00" }] }))).toEqual({
      hours: [
        { day: "tue", opens: 480, closes: 720 },
        { day: "tue", opens: 780, closes: 1020 },
      ],
    });
  });

  it("says what is wrong", () => {
    expect(readWeek("nonsense")).toHaveProperty("error");
    expect(readWeek(week({ mon: [{ opens: "", closes: "12:00" }] }))).toEqual({ error: "Fill in every opening and closing time." });
    expect(readWeek(week({ mon: [{ opens: "18:00", closes: "02:00" }] }))).toHaveProperty("error", expect.stringContaining("past midnight"));
    expect(readWeek(week({ mon: [{ opens: "08:00", closes: "12:00" }, { opens: "11:00", closes: "14:00" }] }))).toEqual({ error: "Two opening times on the same day overlap." });
  });

  it("suggests the next stretch after the last, inside the day", () => {
    expect(nextStretch([])).toEqual({ opens: "08:00", closes: "17:00" });
    expect(nextStretch([{ opens: "08:00", closes: "12:00" }])).toEqual({ opens: "13:00", closes: "16:00" });
    expect(nextStretch([{ opens: "08:00", closes: "00:00" }])).toEqual({ opens: "23:00", closes: "23:59" });
  });
});
