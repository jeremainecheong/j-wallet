// What writes an amount or a date costs a phone more than everything else in the row of a list, so each is made once and kept.
const amounts = new Map<string, { digits: number; write: Intl.NumberFormat }>();
const dates = new Map<string, Intl.DateTimeFormat>();

export function amountWriter(currency: string, locale = "en-US", currencyDisplay: "symbol" | "code" = "symbol") {
  const key = `${locale} ${currency} ${currencyDisplay}`;
  let kept = amounts.get(key);
  if (!kept) {
    const write = new Intl.NumberFormat(locale, { style: "currency", currency, currencyDisplay });
    kept = { digits: write.resolvedOptions().maximumFractionDigits ?? 2, write };
    amounts.set(key, kept);
  }
  return kept;
}

// Without a zone of its own a date is on the device's clock. The offset is part of the key, so whoever lands in another country
// with the page still open reads the new time.
export function writeDate(at: Date, locale: string | undefined, options: Intl.DateTimeFormatOptions): string {
  const key = `${locale} ${options.timeZone ?? at.getTimezoneOffset()} ${JSON.stringify(options)}`;
  let kept = dates.get(key);
  if (!kept) dates.set(key, (kept = new Intl.DateTimeFormat(locale, options)));
  return kept.format(at);
}
