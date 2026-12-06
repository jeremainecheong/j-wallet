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

export function evidenceLabel(field: string): string {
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
