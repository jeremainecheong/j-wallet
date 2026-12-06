// Money crosses the API as integer minor units in a string (GraphQL BigInt),
// so amounts never pass through a JavaScript float.
export type Money = { amountMinor: string; currency: string };

function minorDigits(currency: string): number {
  return new Intl.NumberFormat("en", { style: "currency", currency }).resolvedOptions().maximumFractionDigits ?? 2;
}

export function formatMoney({ amountMinor, currency }: Money, locale = "en-US"): string {
  const minor = BigInt(amountMinor);
  const digits = minorDigits(currency);
  const negative = minor < BigInt(0);
  const abs = negative ? -minor : minor;
  const scale = BigInt(10) ** BigInt(digits);
  const whole = abs / scale;
  const fraction = (abs % scale).toString().padStart(digits, "0");
  // Intl accepts a decimal string, which keeps precision for any int64.
  const decimal = `${negative ? "-" : ""}${whole}${digits > 0 ? `.${fraction}` : ""}`;
  return new Intl.NumberFormat(locale, { style: "currency", currency }).format(decimal as unknown as number);
}

export function covers(available: Money, amount: Money): boolean {
  return available.currency === amount.currency && BigInt(available.amountMinor) >= BigInt(amount.amountMinor);
}

// Parses what a person typed ("12", "12.5", "1,234.56") into minor units, or
// null when it is not a positive amount with at most the currency's decimals.
export function parseMoney(input: string, currency: string): Money | null {
  const digits = minorDigits(currency);
  const text = input.trim().replace(/,/g, "");
  const match = /^(\d{1,15})(?:\.(\d*))?$/.exec(text);
  if (!match) return null;
  const [, whole, fraction = ""] = match;
  if (fraction.length > digits) return null;
  const minor = BigInt(whole) * BigInt(10) ** BigInt(digits) + BigInt(fraction.padEnd(digits, "0") || "0");
  if (minor <= BigInt(0)) return null;
  return { amountMinor: minor.toString(), currency };
}
