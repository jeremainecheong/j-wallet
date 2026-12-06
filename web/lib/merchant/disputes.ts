import type { Dispute } from "./api";

const RESPONDABLE = new Set(["needs_response", "warning_needs_response"]);

// Matches edge_api's rule: needs a response, nothing submitted, not closed.
export function respondable(d: Dispute): boolean {
  return RESPONDABLE.has(d.status) && !d.evidence_details.submitted_at && !d.disposition;
}

export function dueIn(d: Dispute, now = Date.now()): { label: string; urgent: boolean } | null {
  const due = d.evidence_details.due_by;
  if (!due || !respondable(d)) return null;
  const seconds = due - Math.floor(now / 1000);
  if (seconds <= 0) return { label: "Overdue", urgent: true };
  const days = Math.floor(seconds / 86_400);
  const hours = Math.floor((seconds % 86_400) / 3600);
  return { label: days > 0 ? `${days}d ${hours}h left` : `${hours}h left`, urgent: seconds < 2 * 86_400 };
}
