"use client";

// Small pieces shared by the wallet's views.
import { AlertCircle, Check, ChevronRight, Copy, ShieldAlert, ShieldCheck } from "@/components/icons";
import Link from "next/link";
import { useState } from "react";
import { toast } from "sonner";
import { IdentityBadge } from "@/components/identity/IdentityBadge";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";

export function ViewHeader({ title, note, action }: { title: string; note?: string; action?: React.ReactNode }) {
  return (
    <header className="space-y-1 px-4">
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <h1 className="font-display text-[2.15rem] leading-[1.1]">{title}</h1>
        {action}
      </div>
      {note && <p className="text-muted-foreground text-sm">{note}</p>}
    </header>
  );
}

export function Section({ title, action, children }: { title: string; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="space-y-3">
      <div className="section-head flex min-h-8 items-center justify-between pl-4">
        <h2 className="text-[1.05rem] font-semibold tracking-tight">{title}</h2>
        {action}
      </div>
      {children}
    </section>
  );
}

export function TextButton({ onClick, children }: { onClick: () => void; children: React.ReactNode }) {
  return (
    <Button variant="ghost" size="sm" className="text-muted-foreground hover:text-foreground h-8 hover:bg-transparent" onClick={onClick}>
      {children}
    </Button>
  );
}

const LEVEL_PROMPT = {
  SUBMIT_PROFILE: "Add your name to send money and raise limits",
  VERIFY_IDENTITY: "Verify your identity to raise your limits",
  WAIT: "We are checking your document",
  NONE: "Verified. See your limits",
} as const;

// One-line account level. Home shows it only while there is a step to take;
// Account always shows it.
export function LevelRow({ always = false }: { always?: boolean }) {
  const { state } = useBuyerIdentity();
  if (state.kind !== "ready" || (!always && state.identity.nextAction === "NONE")) return null;
  const { tier, nextAction } = state.identity;
  const done = nextAction === "NONE";
  const Icon = done ? ShieldCheck : ShieldAlert;
  return (
    <Link
      href="/wallet/verify"
      className="surface pressable hover:bg-accent/40 flex min-h-14 items-center gap-3 px-4 py-3"
      data-testid="verify-row"
    >
      <Icon className={cn("size-5 shrink-0", done ? "text-success" : "text-warning")} aria-hidden />
      <span className="min-w-0 flex-1 text-sm">
        <span className="sr-only">{tier}: </span>
        {LEVEL_PROMPT[nextAction]}
      </span>
      {always && <IdentityBadge tier={tier} />}
      <ChevronRight className="text-muted-foreground size-5 shrink-0" aria-hidden />
    </Link>
  );
}

export function CopyField({ value, what = "Buyer id", testId = "buyer-id" }: { value: string; what?: string; testId?: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <div className="bg-muted flex items-center gap-2 rounded-xl py-1 pr-1 pl-3">
      <code className="flex-1 truncate font-mono text-sm" data-testid={testId}>
        {value}
      </code>
      <Button
        variant="ghost"
        size="icon"
        className="size-9"
        aria-label={`Copy ${what.toLowerCase()}`}
        onClick={async () => {
          try {
            await navigator.clipboard.writeText(value);
            setCopied(true);
            toast.success(`${what} copied`);
            setTimeout(() => setCopied(false), 1500);
          } catch {
            toast.error("Could not copy. Select it and copy it instead.");
          }
        }}
      >
        {copied ? <Check /> : <Copy />}
      </Button>
    </div>
  );
}

// The amount is the point of the sheet, so it is set like one.
export function AmountField({ id, value, onChange, currency }: { id: string; value: string; onChange: (v: string) => void; currency: string }) {
  return (
    <div className="bg-foreground/4 focus-within:ring-ring/50 rounded-3xl px-5 pt-4 pb-3 transition-shadow focus-within:ring-[3px]">
      <Label htmlFor={id} className="text-muted-foreground justify-center font-normal">
        Amount ({currency})
      </Label>
      <input
        id={id}
        inputMode="decimal"
        value={value}
        onChange={(event) => onChange(event.target.value)}
        placeholder="0.00"
        autoComplete="off"
        className="tabular placeholder:text-foreground/25 w-full bg-transparent text-center text-[2.9rem] big-text:text-[13vw] leading-tight font-semibold tracking-tight outline-none"
      />
    </div>
  );
}

export function MoveError({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertDescription>{message}</AlertDescription>
    </Alert>
  );
}
