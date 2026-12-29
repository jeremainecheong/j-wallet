// Stripe's text evidence fields that core accepts (file uploads are out of scope).
export const EVIDENCE_FIELDS = [
  "product_description",
  "customer_name",
  "customer_email_address",
  "billing_address",
  "service_date",
  "shipping_carrier",
  "shipping_tracking_number",
  "shipping_date",
  "shipping_address",
  "refund_policy_disclosure",
  "refund_refusal_explanation",
  "cancellation_policy_disclosure",
  "cancellation_rebuttal",
  "duplicate_charge_explanation",
  "duplicate_charge_id",
  "customer_purchase_ip",
  "access_activity_log",
  "uncategorized_text",
] as const;

const LABELS: Record<string, string> = {
  product_description: "What you sold",
  customer_name: "Buyer's name",
  customer_email_address: "Buyer's email",
  shipping_carrier: "Who delivered it",
  shipping_tracking_number: "Tracking number",
  refund_policy_disclosure: "How the buyer saw your refund policy",
  refund_refusal_explanation: "Why you refused a refund",
  cancellation_policy_disclosure: "How the buyer saw your cancellation policy",
  cancellation_rebuttal: "Why the subscription was not cancelled in time",
  duplicate_charge_explanation: "Why this is not the same charge twice",
  duplicate_charge_id: "The other payment's number",
  customer_purchase_ip: "The buyer's internet address (IP)",
  access_activity_log: "When the buyer used what they bought",
  uncategorized_text: "Anything else the bank should know",
};

export function evidenceLabel(field: string): string {
  if (LABELS[field]) return LABELS[field];
  const words = field.replace(/_/g, " ").replace(/\bip\b/, "IP").replace(/\bid\b/, "ID");
  return words.charAt(0).toUpperCase() + words.slice(1);
}

// Long-form fields get a textarea.
export const LONG_FIELDS = new Set([
  "product_description",
  "refund_policy_disclosure",
  "refund_refusal_explanation",
  "cancellation_policy_disclosure",
  "cancellation_rebuttal",
  "duplicate_charge_explanation",
  "access_activity_log",
  "uncategorized_text",
]);
