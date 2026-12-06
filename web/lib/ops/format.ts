// Formatting for the ops console. Amounts arrive as strings of integer minor
// units (GraphQL BigInt) and are never converted to floating point.

const fractionDigitsCache = new Map<string, number>();

export function fractionDigits(currency: string): number {
  let digits = fractionDigitsCache.get(currency);
  if (digits === undefined) {
    try {
      digits = new Intl.NumberFormat("en-US", { style: "currency", currency }).resolvedOptions().maximumFractionDigits ?? 2;
    } catch {
      digits = 2;
    }
    fractionDigitsCache.set(currency, digits);
  }
  return digits;
}

// "123456" minor units of USD -> "1234.56", exactly.
export function minorToDecimal(minor: string | number | bigint, currency: string): string {
  const value = BigInt(minor);
  const digits = fractionDigits(currency);
  const negative = value < BigInt(0);
  const abs = negative ? -value : value;
  const scale = BigInt(10) ** BigInt(digits);
  const whole = (abs / scale).toString();
  const fraction = digits > 0 ? "." + (abs % scale).toString().padStart(digits, "0") : "";
  return `${negative ? "-" : ""}${whole}${fraction}`;
}

export function formatMoney(minor: string | number | bigint | null | undefined, currency: string | null | undefined): string {
  if (minor === null || minor === undefined || !currency) return "—";
  const decimal = minorToDecimal(minor, currency);
  try {
    const format = new Intl.NumberFormat("en-US", { style: "currency", currency, currencyDisplay: "code" }).format;
    // Intl formats a decimal string exactly; the cast covers older lib typings.
    return format(decimal as unknown as number);
  } catch {
    return `${currency} ${decimal}`;
  }
}

export function formatAge(seconds: number): string {
  if (seconds < 60) return `${Math.max(0, Math.floor(seconds))}s`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes}m`;
  const hours = Math.floor(minutes / 60);
  if (hours < 48) return `${hours}h ${minutes % 60}m`;
  const days = Math.floor(hours / 24);
  return `${days}d ${hours % 24}h`;
}

// Times are shown in UTC so that every operator reads the same value.
export function formatTime(iso: string | null | undefined): string {
  if (!iso) return "—";
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return `${date.toISOString().slice(0, 16).replace("T", " ")} UTC`;
}

export function secondsBetween(fromIso: string, to: Date): number {
  return Math.floor((to.getTime() - new Date(fromIso).getTime()) / 1000);
}

export const AGE_BUCKET_LABELS: Record<string, string> = {
  lt_1d: "Under 1 day",
  d1_3: "1 to 3 days",
  d3_7: "3 to 7 days",
  gt_7d: "Over 7 days",
};

export function humanize(value: string | null | undefined): string {
  if (!value) return "—";
  const words = value.replaceAll("_", " ").toLowerCase();
  return words.charAt(0).toUpperCase() + words.slice(1);
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function isUuid(value: string | null | undefined): value is string {
  return !!value && UUID.test(value);
}
