// Plain-language labels for buyer KYC tiers and limits.
import type { BuyerTier, WalletLimits } from "@/graphql/identity";
import { formatMoney } from "./money";

export const TIERS: BuyerTier[] = ["UNVERIFIED", "BASIC", "VERIFIED"];

export const TIER_LABEL: Record<BuyerTier, string> = {
  UNVERIFIED: "Unverified",
  BASIC: "Basic",
  VERIFIED: "Verified",
};

export const TIER_SUMMARY: Record<BuyerTier, string> = {
  UNVERIFIED: "Hold and top up a little, and pay shops. Sending money to people needs a profile.",
  BASIC: "Your name and country are on file. Send money to people, with moderate limits.",
  VERIFIED: "Your identity document was checked. No balance cap and the highest limits.",
};

// The limits every tier gets, as core enforces them (Identity::Limits). Shown
// on the verify page so buyers see what each step unlocks; the buyer's own
// limits always come from the API.
export const TIER_LIMITS: Record<BuyerTier, WalletLimits> = {
  UNVERIFIED: {
    maxBalanceMinor: "25000",
    topupWindowMinor: "25000",
    sendWindowMinor: "0",
    maxSendMinor: "0",
    windowDays: 30,
  },
  BASIC: {
    maxBalanceMinor: "200000",
    topupWindowMinor: "200000",
    sendWindowMinor: "100000",
    maxSendMinor: "50000",
    windowDays: 30,
  },
  VERIFIED: {
    maxBalanceMinor: null,
    topupWindowMinor: "5000000",
    sendWindowMinor: null,
    maxSendMinor: "1000000",
    windowDays: 30,
  },
};

export type LimitRow = { label: string; value: string };

// Limits are in minor units of the wallet's currency.
export function describeLimits(limits: WalletLimits, currency = "USD"): LimitRow[] {
  const money = (minor: string | null) => (minor === null ? "No limit" : formatMoney({ amountMinor: minor, currency }));
  const sending = BigInt(limits.maxSendMinor) === BigInt(0);
  return [
    { label: "Wallet balance", value: money(limits.maxBalanceMinor) },
    {
      label: `Top-ups per ${limits.windowDays} days`,
      value: money(limits.topupWindowMinor),
    },
    {
      label: "Send to people, each time",
      value: sending ? "Not allowed" : money(limits.maxSendMinor),
    },
    {
      label: `Send to people per ${limits.windowDays} days`,
      value: sending ? "Not allowed" : money(limits.sendWindowMinor),
    },
  ];
}

// Why Stripe Identity could not verify the last attempt, for people.
const CHECK_ERRORS: Record<string, string> = {
  consent_declined: "You declined to share your document.",
  document_expired: "The document has expired.",
  document_type_not_supported: "That type of document is not supported.",
  document_unverified_other: "The document could not be verified.",
  selfie_face_mismatch: "The selfie did not match the document photo.",
  selfie_unverified_other: "The selfie could not be verified.",
  under_supported_age: "You must be an adult to verify.",
};

export function checkErrorMessage(code: string | null): string | null {
  if (!code) return null;
  return CHECK_ERRORS[code] ?? "The check did not pass.";
}

// A common set for the profile form; any ISO 3166-1 alpha-2 code is accepted.
export const COUNTRIES = [
  "US",
  "SG",
  "GB",
  "CA",
  "AU",
  "NZ",
  "IE",
  "DE",
  "FR",
  "NL",
  "ES",
  "IT",
  "JP",
  "MY",
  "IN",
  "HK",
];

export function countryName(code: string, locale = "en"): string {
  try {
    return new Intl.DisplayNames([locale], { type: "region" }).of(code) ?? code;
  } catch {
    return code;
  }
}
