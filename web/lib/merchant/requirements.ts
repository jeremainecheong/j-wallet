// Stripe names what an account still needs in field codes, such as
// individual.dob.day. Merchants read the few things those add up to.
const GROUPS: [RegExp, string][] = [
  [/verification/, "an identity document"],
  [/^(business_profile|business_type|company)/, "details about your business"],
  [/^(individual|person|representative|owners|directors|executives)/, "details about you"],
  [/^external_account/, "a bank account for payouts"],
  [/^tos_acceptance/, "your agreement to the terms"],
];

export function neededInWords(codes: string[]): string {
  const words = new Set(codes.map((code) => GROUPS.find(([pattern]) => pattern.test(code))?.[1] ?? "a few more details"));
  return new Intl.ListFormat("en", { type: "conjunction" }).format(words);
}
