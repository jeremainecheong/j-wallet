import { Badge } from "@/components/ui/badge";

type Tone = "success" | "warning" | "destructive" | "info" | "secondary" | "outline";

// One mapping from any status we show (orders, card payments, refunds,
// webhooks, recon, disputes) to a badge tone, so a colour means the same
// thing on every screen.
const TONES: Record<string, Tone> = {
  completed: "success",
  captured: "success",
  succeeded: "success",
  delivered: "success",
  enabled: "success",
  done: "success",
  won: "success",
  selling: "success",
  warning_closed: "success",
  authorized: "info",
  approved: "info",
  pending: "warning",
  requires_action: "warning",
  capture_requested: "info",
  cancel_requested: "warning",
  unknown: "warning",
  claimed: "warning",
  under_review: "warning",
  warning_under_review: "warning",
  created: "secondary",
  queued: "secondary",
  accepted: "secondary",
  declined: "destructive",
  failed: "destructive",
  lost: "destructive",
  needs_response: "destructive",
  warning_needs_response: "destructive",
  dead: "destructive",
  voided: "outline",
  refunded: "outline",
  paid: "success",
  in_transit: "info",
  transferred: "info",
  canceled: "outline",
  disabled: "outline",
  off: "outline",
  sold_out: "secondary",
  active: "success",
  used_up: "secondary",
  ended: "outline",
};

export function statusLabel(status: string): string {
  const words = status.toLowerCase().replace(/_/g, " ");
  return words.charAt(0).toUpperCase() + words.slice(1);
}

// The tones are made for paper. On the black vault a badge takes the text's own colour.
export function StatusBadge({ status, label, onVault = false }: { status: string; label?: string; onVault?: boolean }) {
  return (
    <Badge variant={onVault ? "gold" : (TONES[status.toLowerCase()] ?? "secondary")}>
      <span className="size-1.5 rounded-full bg-current opacity-80" aria-hidden />
      {label ?? statusLabel(status)}
    </Badge>
  );
}
