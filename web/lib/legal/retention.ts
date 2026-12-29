// How long we keep what, for the public privacy page. The clean-up runs from
// ruby/core/packs/personal_data/config/retention.yml; retention.test.ts fails when the two differ.
export const RETENTION: { what: string; keep: string }[] = [
  { what: "Sign-in codes", keep: "2 days" },
  { what: "Unfinished passkey sign-ins", keep: "1 day" },
  { what: "Records that stop a payment from being made twice when a request is repeated", keep: "30 days" },
  { what: "Email addresses given to keep a reward for later", keep: "30 days" },
  { what: "Emails we sent you", keep: "90 days" },
  { what: "Ended dashboard sessions, with their device and network address", keep: "90 days" },
  { what: "Team invites that were used, withdrawn or ran out", keep: "90 days" },
  { what: "Notifications sent to a shop's own systems", keep: "90 days" },
  { what: "Messages from our payment processor", keep: "180 days" },
  { what: "Email addresses given for a receipt when paying without an account", keep: "1 year" },
  { what: "Names, email addresses and notes on orders picked up at a shop", keep: "1 year" },
  { what: "Names, messages and email addresses on gift cards", keep: "1 year" },
  { what: "Browsers you signed in from and no longer use, as a code", keep: "1 year" },
  { what: "Checks for fraud, with the network address and browser as a code", keep: "2 years" },
  { what: "Closed conversations with support", keep: "2 years" },
  { what: "Who a deleted account belonged to", keep: "5 years" },
];
