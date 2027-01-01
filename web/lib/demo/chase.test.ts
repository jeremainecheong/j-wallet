import { describe, expect, it } from "vitest";
import { caught, seconds, upTo } from "./chase";
import recording from "./chaseRecording.json";

describe("a chase", () => {
  it("plays back in the order it happened: three let through, noticed, and the fourth stopped", () => {
    const told = [0, 1000, 2600, recording.found.at, 60_000].map((ms) => upTo(recording, ms));
    expect(told.map(({ hops, found, over }) => [hops.length, found !== null, over])).toEqual([
      [0, false, false],
      [1, false, false],
      [3, false, false],
      [3, true, false],
      [4, true, true],
    ]);
    expect(told.map(caught)).toEqual([false, false, false, false, true]);
  });

  it("has a recording in which every check but the last found nothing", () => {
    expect(recording.hops.map(({ points, went }) => [points >= recording.stops_at, went])).toEqual([[false, true], [false, true], [false, true], [true, false]]);
    expect(seconds(recording.found.after)).toBe("0.5 s");
  });
});
