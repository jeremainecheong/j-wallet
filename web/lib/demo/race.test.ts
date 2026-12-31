import { describe, expect, it } from "vitest";
import { finish, writtenBy, type Lane } from "./race";
import recording from "./raceRecording.json";

const lane: Lane = { every: 20, counts: [0, 40, 90, 120] };

describe("the race of the two ledgers", () => {
  it("counts only what was already written down", () => {
    expect([0, 19, 20, 40, 65, 9_000].map((ms) => writtenBy(lane, ms, 100))).toEqual([0, 0, 0, 40, 90, 100]);
    expect(finish(lane, 100)).toBe(80);
  });

  it("has a recording in which both get to the end, and never lose any on the way", () => {
    for (const { counts } of [recording.database, recording.engine]) {
      expect(counts.at(-1)).toBeGreaterThanOrEqual(recording.payments);
      expect(counts.every((count, i) => i === 0 || count >= counts[i - 1])).toBe(true);
    }
  });
});
