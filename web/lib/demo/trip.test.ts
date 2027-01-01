import { describe, expect, it } from "vitest";
import { corners, PLACES, SIZE, WIRES, wireBetween, type Layout } from "./map";
import { ACTS, after, END, startOf } from "./path";
import { certain, tell, timed, type TripWire } from "./trip";
import recording from "./tripRecording.json";

const recorded = recording as unknown as TripWire;
const keys = (trip: TripWire) => tell(trip).map(({ key }) => key);

describe("the story of a payment", () => {
  it("tells the recorded one from the press of Pay to the receipt, in the order it happened", () => {
    const steps = tell(recorded);
    expect(new Set(keys(recorded))).toEqual(new Set(["press", "limits", "begun", "workflow", "charge", "called", "booked", "answer", "news", "told", "sealed", "receipt"]));
    for (const half of [steps.filter(({ after: late }) => !late), steps.filter(({ after: late }) => late)]) expect(half.map(({ at }) => at)).toEqual(half.map(({ at }) => at).toSorted((a, b) => a - b));
    expect(steps.find(({ key }) => key === "booked")!.text).toBe("$4.50 from you, $4.07 to the shop, $0.43 to us. It adds up to zero or it is not saved.");
  });

  it("only ever walks along wires that are there", () => {
    const early = { ...recorded, spans: recorded.spans.filter(({ name }) => name !== "db transaction") };
    for (const trip of [recorded, early, { ...recorded, way: "balance" as const }]) for (const { way } of tell(trip)) for (const [i, id] of way.slice(1).entries()) expect(() => wireBetween(way[i], id)).not.toThrow();
  });

  it("says so when Stripe’s call moved the money before its answer did", () => {
    const early = { ...recorded, spans: recorded.spans.filter(({ name }) => name !== "db transaction") };
    expect(tell(early).find(({ key }) => key === "booked")!.way[0]).toBe("bridge");
  });

  it("knows that Pay was pressed before anybody has said so, and adds the rest as it is heard", () => {
    const fresh: TripWire = { ...recorded, over: false, spans: [], marks: [] };
    expect(keys(fresh)).toEqual(["press"]);
    expect(keys({ ...fresh, marks: recorded.marks.filter(({ kind }) => kind === "booked") })).toEqual(["press", "booked"]);
    expect(keys({ ...recorded, over: false })).toEqual(keys(recorded));
  });

  it("lets nobody walk past a step that may still be reported", () => {
    const sure = (trip: Partial<TripWire>) => certain({ ...recorded, over: false, ...trip }, tell({ ...recorded, over: false, ...trip }));
    const from = (...services: string[]) => recorded.spans.filter(({ service }) => services.includes(service));
    // The database has it all, and no service has said how it came about.
    expect(sure({ spans: [] })).toBe(1);
    expect(sure({ spans: from("edge-api") })).toBe(2);
    expect(sure({ spans: from("edge-api", "core") })).toBe(4);
    expect(sure({ spans: from("edge-api", "core", "stripe-bridge-worker"), marks: recorded.marks.filter(({ kind }) => kind !== "mailed") })).toBe(8);
    expect(sure({})).toBe(tell(recorded).length);
    expect(sure({ over: true, spans: [] })).toBe(tell({ ...recorded, spans: [] }).length);
    expect(sure({ way: "balance" })).toBeGreaterThanOrEqual(4);
  });

  it("leaves out what nobody reported", () => {
    expect(keys({ ...recorded, spans: [], marks: [] })).toEqual([]);
    expect(keys({ ...recorded, spans: [], marks: [{ kind: "told", at: 12 }] })).toEqual(["told"]);
    expect(keys({ ...recorded, way: "balance" })).not.toContain("charge");
  });

  it("never claims a split it cannot see", () => {
    const odd = { ...recorded, marks: [{ kind: "booked" as const, at: 5, lines: [-450, 450] }] };
    expect(tell(odd).find(({ key }) => key === "booked")!.text).toBe("$4.50 is written down in lines that add up to zero, or not at all.");
  });

  it("gives times as people read them", () => {
    expect([0, 0.47, 9.96, 412.4, 999.6, 1240].map(timed)).toEqual(["0 ms", "0.5 ms", "10 ms", "412 ms", "1.0 s", "1.2 s"]);
  });
});

describe("the map", () => {
  it.each(Object.keys(SIZE) as Layout[])("keeps every part and wire of the %s one on the paper, with no two parts in one spot", (layout) => {
    const { width, height } = SIZE[layout];
    for (const [x, y] of [...PLACES.map((place) => place[layout]), ...WIRES.flatMap((wire) => corners(wire, layout))]) {
      expect(x).toBeGreaterThan(0);
      expect(x).toBeLessThan(width);
      expect(y).toBeGreaterThan(0);
      expect(y).toBeLessThan(height);
    }
    expect(new Set(PLACES.map((place) => place[layout].join())).size).toBe(PLACES.length);
  });

  it("has only upright and level wires", () => {
    for (const layout of Object.keys(SIZE) as Layout[]) for (const wire of WIRES) for (const [i, [x, y]] of corners(wire, layout).slice(1).entries()) expect([x, y].some((v, axis) => v === corners(wire, layout)[i][axis])).toBe(true);
  });
});

describe("the guided way", () => {
  it("leads from each thing to the next, and then to the end", () => {
    expect(ACTS.map(({ slug }) => after(slug).href)).toEqual([...ACTS.slice(1).map(({ slug }) => startOf(slug)), startOf(END)]);
  });
});
