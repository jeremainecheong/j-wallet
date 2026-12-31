import { describe, expect, it } from "vitest";
import { ending, gap, REGIONS, takesOver, waiting, type Answer, type Recording } from "./region";
import data from "./regionRecording.json";

const recording = data as unknown as Recording;

describe("the lost region", () => {
  it("counts who is still waiting", () => {
    const answers: Answer[] = [[-100, -50, 0], [-20, 6_000, 1], [100, 6_100, 1]];
    expect([-60, 0, 200, 6_050, 7_000].map((ms) => waiting(answers, ms))).toEqual([1, 1, 2, 1, 0]);
    expect(gap(answers)).toEqual({ from: 0, to: 6_000 });
  });

  it.each(REGIONS)("plays a run without $name in which everybody was paid once", ({ id }) => {
    const loss = recording.losses[id];
    const { from, to } = gap(loss.answers);
    expect(loss.confirmed).toBe(loss.asked);
    expect((to - from) / 1000).toBeCloseTo(loss.silence, 0);
    expect(waiting(loss.answers, ending(loss))).toBeLessThan(10);
  });

  it("stops for some seconds only when the region that leads is lost", () => {
    expect(recording.losses.singapore.silence).toBeGreaterThan(1);
    expect(recording.losses["kuala-lumpur"].silence).toBeLessThan(1);
    expect(recording.losses.jakarta.silence).toBeLessThan(1);
    const next = REGIONS.map(({ id }) => REGIONS[takesOver(recording.losses[id].answers)].id);
    expect(next).toEqual(["kuala-lumpur", "singapore", "singapore"]);
  });
});
