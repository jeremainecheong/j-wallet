import { describe, expect, it } from "vitest";
import { includesText, leftText, nextOne, plural, type Includes } from "./includes";

const coffee: Includes = { name: "coffee", count: 1, every: "day" };
const lesson: Includes = { name: "class", count: 8, every: "period" };
const month = { unit: "MONTH", count: 1 } as const;

describe("what a plan includes", () => {
  it("reads like a sign in a shop", () => {
    expect(includesText(coffee, month)).toBe("1 coffee a day");
    expect(includesText(lesson, month)).toBe("8 classes a month");
    expect(includesText({ ...lesson, name: "box", count: 2 }, { unit: "WEEK", count: 2 })).toBe("2 boxes every 2 weeks");
  });

  it("counts what is left", () => {
    expect(leftText(1, coffee, month)).toBe("1 coffee left today");
    expect(leftText(0, coffee, month)).toBe("No coffees left today");
    expect(leftText(5, lesson, month)).toBe("5 classes left this month");
    expect(leftText(5, lesson, { unit: "MONTH", count: 3 })).toBe("5 classes left for now");
  });

  it("names the next one", () => {
    expect(nextOne(coffee)).toBe("today's coffee");
    expect(nextOne({ ...coffee, count: 2 })).toBe("a coffee");
    expect(nextOne({ ...lesson, name: "iced tea" })).toBe("an iced tea");
  });

  it("makes plurals", () => {
    expect(["pastry", "bubble tea", "day", "sandwich", "bag of beans"].map(plural)).toEqual(["pastries", "bubble teas", "days", "sandwiches", "bags of beans"]);
  });
});
