import { describe, expect, it } from "vitest";
import { arrived, before, dueIn, inStage, pieces } from "./queue";
import type { QueueOrder } from "./types";

const order = (id: string, state = "new", ready_by = 0) => ({ id, state, ready_by, lines: [{ quantity: 2 }, { quantity: 1 }] }) as unknown as QueueOrder;

describe("the staff's queue", () => {
  it("knows what is new to this till", () => {
    const orders = [order("a"), order("b"), order("c", "ready")];
    expect(arrived(new Set(["a"]), orders).map(({ id }) => id)).toEqual(["b"]);
    expect(inStage(orders, "ready")).toHaveLength(1);
    expect(pieces(orders[0])).toBe(3);
  });

  it("says when an order is due, and shouts only when it is late", () => {
    expect(dueIn(order("a", "new", 600), 0)).toEqual({ text: "In 10 min", late: false });
    expect(dueIn(order("a", "new", 0), 0)).toEqual({ text: "Due now", late: false });
    expect(dueIn(order("a", "preparing", 0), 180)).toEqual({ text: "3 min late", late: true });
    expect(dueIn(order("a", "ready", 0), 180)).toEqual({ text: null, late: false });
    expect(dueIn(order("a", "new", 36_000), 0)).toEqual({ text: null, late: false });
  });

  it("goes back one step", () => {
    expect([before("new"), before("ready"), before("collected")]).toEqual([null, "preparing", "ready"]);
  });
});
