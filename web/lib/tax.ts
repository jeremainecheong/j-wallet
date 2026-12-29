// Sales tax, worked out the same way as ruby/core/packs/tax: once for everything sold under one rate, rounded half up,
// then shared over those lines by the largest remainder. Both are tested with the same examples (tax_quotes.json).
export const UNTAXED = "none";
// Chosen in a form instead of a rate, because a form control cannot hold an empty choice.
export const NO_RATE = "none";

export type TaxRate = { id: string; name: string; percent_ppm: number };
// rates are the ones in use. inclusive: the shop's prices already have the tax in them.
export type TaxSettings = { rates: TaxRate[]; default_rate: string | null; inclusive: boolean; number: string };
export type TaxAmount = { name: string; percent_ppm: number; amount: number };

export const NO_TAX: TaxSettings = { rates: [], default_rate: null, inclusive: false, number: "" };

const WHOLE = 1_000_000;

// What a product's own choice comes to: nothing chosen, or a rate that is gone, is the shop's usual rate.
export function rateFor(settings: TaxSettings, chosen: string | null | undefined): TaxRate | null {
  if (chosen === UNTAXED) return null;
  const find = (id: string | null | undefined) => settings.rates.find((rate) => rate.id === id);
  return find(chosen) ?? find(settings.default_rate) ?? null;
}

export type Priced = { amount: number; rate: TaxRate | null };

// Amounts go up to 1,000,000 minor units and rates to 500,000, so every product fits a double exactly.
export function quote(lines: Priced[], inclusive: boolean) {
  const due = lines.map(({ amount }) => amount);
  const tax = lines.map(() => 0);
  const taxes: TaxAmount[] = [];
  const rates = [...new Set(lines.flatMap(({ rate }) => (rate ? [rate] : [])))];
  for (const { id, name, percent_ppm } of rates) {
    const per = inclusive ? WHOLE + percent_ppm : WHOLE;
    const taxed = lines.flatMap(({ amount, rate }, i) => (rate?.id === id ? [{ i, share: amount * percent_ppm }] : []));
    const sum = taxed.reduce((total, { share }) => total + share, 0);
    const owed = Math.floor((2 * sum + per) / (2 * per));
    for (const { i, share } of taxed) tax[i] = Math.floor(share / per);
    const left = owed - taxed.reduce((total, { i }) => total + tax[i], 0);
    [...taxed]
      .sort((a, b) => (b.share % per) - (a.share % per) || a.i - b.i)
      .slice(0, left)
      .forEach(({ i }) => (tax[i] += 1));
    taxes.push({ name, percent_ppm, amount: owed });
    if (!inclusive) for (const { i } of taxed) due[i] += tax[i];
  }
  return { due, tax, taxes, total: due.reduce((total, amount) => total + amount, 0) };
}

// 88750 is 8.875%.
export const percent = (ppm: number) => `${ppm / 10_000}%`;

// "8.875" as parts per million, or null when it is not a rate a shop can have.
export function parsePercent(text: string): number | null {
  const match = /^(\d{1,2})(?:\.(\d{0,4}))?$/.exec(text.trim().replace(/%$/, "").trim());
  if (!match) return null;
  const ppm = Number(match[1]) * 10_000 + Number((match[2] ?? "").padEnd(4, "0"));
  return ppm <= 500_000 ? ppm : null;
}
