import { describe, expect, it } from "vitest";
import type { Dispute } from "./api";
import { dueIn, respondable } from "./disputes";

const base: Dispute = {
  id: "d",
  payment: "p",
  amount: 1000,
  currency: "usd",
  reason: "fraudulent",
  status: "needs_response",
  disposition: null,
  evidence: {},
  evidence_details: { due_by: 1_000_000 + 3 * 86_400, submitted_at: null, has_evidence: false },
  funds_movements: [],
  created: 1_000_000,
  closed_at: null,
};

describe("respondable", () => {
  it("needs a response, no submission and no disposition", () => {
    expect(respondable(base)).toBe(true);
    expect(respondable({ ...base, status: "under_review" })).toBe(false);
    expect(respondable({ ...base, evidence_details: { ...base.evidence_details, submitted_at: 5 } })).toBe(false);
    expect(respondable({ ...base, disposition: "accepted" })).toBe(false);
  });
});

describe("dueIn", () => {
  it("counts down and flags the last two days", () => {
    expect(dueIn(base, 1_000_000_000)).toEqual({ label: "3d 0h left", urgent: false });
    expect(dueIn(base, (1_000_000 + 2 * 86_400) * 1000)).toEqual({ label: "1d 0h left", urgent: true });
    expect(dueIn(base, (1_000_000 + 4 * 86_400) * 1000)).toEqual({ label: "Overdue", urgent: true });
    expect(dueIn({ ...base, status: "won" })).toBeNull();
  });
});
