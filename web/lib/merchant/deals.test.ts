import { describe, expect, it } from "vitest";
import { costPercent, dealName, dealText, packProblem, packTerms, problemWith, totals, type Deal } from "./deals";

const terms = (price: number, value: number) => ({ currency: "USD", price, value });

describe("prepaid deals", () => {
  it("says what a deal is", () => {
    expect(dealText(terms(5_000, 5_500))).toBe("Pay $50, get $55");
    expect(dealText(terms(2_050, 2_500))).toBe("Pay $20.50, get $25");
    expect(costPercent(terms(5_000, 5_500))).toBe(9.1);
  });

  it("refuses the terms core refuses", () => {
    expect(problemWith(terms(5_000, 5_500))).toBeNull();
    expect(problemWith(terms(5_000, 7_500))).toBeNull();
    expect(problemWith(terms(5_000, 7_501))).toBe("The most you can give for $50 is $75.");
    expect(problemWith(terms(5_000, 5_000))).toBe("Give them more than they pay.");
    expect(problemWith(terms(499, 550))).toBe("Customers can pay between $5 and $500.");
    expect(problemWith(terms(NaN, 550))).toBe("Customers can pay between $5 and $500.");
  });

  it("puts a deal in things", () => {
    const pack = { name: "Flat white", pieces: 10, paid_pieces: 9 };
    expect(packTerms({ currency: "USD", one: 500, ...pack })).toEqual(terms(4_500, 5_000));
    expect(dealName({ ...terms(4_500, 5_000), item: pack })).toBe("Flat white, 10 for the price of 9");
    expect(packProblem(pack, 500, "USD")).toBeNull();
    expect(packProblem({ ...pack, name: "" }, 500, "USD")).toBe("Say what it is, like Flat white.");
    expect(packProblem({ ...pack, paid_pieces: 10 }, 500, "USD")).toBe("They pay for fewer than they get.");
    expect(packProblem({ ...pack, paid_pieces: 5 }, 500, "USD")).toBe("That is more than a third off. Give fewer free.");
    expect(packProblem(pack, 20, "USD")).toBe("That comes to $1.80. Customers can pay between $5 and $500.");
  });

  it("adds up what was sold and what is still to spend", () => {
    const made = (sold: number, taken: number, unspent: number) => ({ sold, taken: { amount_minor: taken, currency: "USD" }, unspent: { amount_minor: unspent, currency: "USD" } }) as Deal;
    expect(totals([made(2, 10_000, 4_400), made(1, 2_000, 0)])).toEqual({ sold: 3, taken: 12_000, unspent: 4_400 });
  });
});
