import { describe, expect, it } from "vitest";
import { addDays, blankLine, draftOf, named, newDraft, previewOf, toBody } from "./invoiceDraft";
import type { Invoice } from "./invoices";

const settings = { address: "", note: "Thank you", due_days: 14, remind: true, today: "2027-01-01" };
const plants = { ...blankLine(0), name: "Plants", quantity: "2.5", price: "160" };
const draft = { ...newDraft("invoice", settings, "2026-12-29"), customerName: "Ada", lines: [plants, blankLine(1)] };

describe("writing an invoice", () => {
  it("starts from the shop's settings", () => {
    expect(draft).toMatchObject({ dueOn: "2027-01-12", note: "Thank you", remind: true });
    expect(newDraft("quote", settings, "2026-12-29").dueOn).toBe("2027-01-28");
    expect(addDays("2027-02-28", 1)).toBe("2027-03-01");
  });

  it("leaves empty lines out and sends money in cents", () => {
    expect(toBody(draft)).toMatchObject({ body: { customer_name: "Ada", deposit: "0", lines: [{ name: "Plants", quantity: "2.5", price: "16000", tax_rate: "" }] } });
  });

  it("takes the price and tax of what the shop sells already, but never over a price typed by hand", () => {
    const products = [{ name: "Fern", price: 1_850, tax_rate: "none" }, { name: "Pot", price: 900 }];
    const fern = { ...blankLine(0), ...named(blankLine(0), "Fern", products) };
    expect(fern).toMatchObject({ name: "Fern", price: "18.50", taxRate: "none" });
    expect(named(fern, "Pot", products)).toEqual({ name: "Pot", price: "9.00", taxRate: "" });
    expect(named({ ...fern, price: "15" }, "Pot", products)).toEqual({ name: "Pot" });
    expect(named(fern, "Fer", products)).toEqual({ name: "Fer" });
  });

  it("says what is missing, and where", () => {
    const field = (changes: Partial<typeof draft>) => {
      const result = toBody({ ...draft, ...changes });
      return "problem" in result ? result.problem.field : null;
    };
    expect(field({ customerName: " " })).toBe("customer-name");
    expect(field({ customerEmail: "ada" })).toBe("customer-email");
    expect(field({ lines: [blankLine(7)] })).toBe("line-7-name");
    expect(field({ lines: [{ ...plants, price: "" }] })).toBe("line-0-price");
    expect(field({ lines: [{ ...plants, quantity: "0" }] })).toBe("line-0-quantity");
    expect(field({ lines: [{ ...plants, price: "0" }] })).toBe("line-0-price");
    expect(field({ lines: [plants, { ...plants, key: 1, price: "0" }] })).toBeNull();
    expect(field({ askDeposit: true })).toBe("deposit");
    expect(field({ kind: "quote", dueDays: "x" })).toBe("due-days");
  });

  it("previews without tax until the totals are known", () => {
    const shop = { name: "Fern", address: null, taxNumber: null };
    expect(previewOf(draft, shop, null)).toMatchObject({ total: "40000", taxes: [], lines: [{ amount: "40000" }] });
    const saved = { subtotal: 40_000, total: 43_300, tax_inclusive: false, taxes: [{ name: "Tax", percent_ppm: 82_500, amount: 3_300 }] } as Invoice;
    expect(previewOf(draft, shop, saved)).toMatchObject({ total: "43300", taxes: [{ amount: "3300" }] });
  });

  it("copies an old one with a new date", () => {
    const old = {
      kind: "invoice", customer_name: "Ada", customer_email: null, customer_address: "", due_on: "2025-01-01", due_days: null, deposit: 5_000,
      part_payments: true, remind: false, note: "", lines: [{ name: "Plants", quantity: "1", price: 1_250, tax_rate: "none" }],
    } as unknown as Invoice;
    expect(draftOf(old, { settings, today: "2026-12-29" })).toMatchObject({ dueOn: "2027-01-12", askDeposit: true, deposit: "50.00", lines: [{ price: "12.50", taxRate: "none" }] });
    expect(draftOf(old).dueOn).toBe("2025-01-01");
  });
});
