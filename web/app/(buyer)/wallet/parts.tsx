"use client";

// Small pieces shared by the wallet's views.
import { ArtIcon, type ArtIconName } from "@/components/art-icons";
import { AlertCircle, Check, ChevronRight, Copy, RefreshCw, ShieldAlert, ShieldCheck } from "@/components/icons";
import Link from "next/link";
import { useState } from "react";
import { toast } from "sonner";
import { IdentityBadge } from "@/components/identity/IdentityBadge";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { cn } from "@/lib/utils";

/** A tab of the wallet: what it is about, which stays in sight on a wide screen, and beside it the rows. */
export function Tab({ side, children }: { side: React.ReactNode; children: React.ReactNode }) {
  return (
    <div className="lg:grid lg:grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] lg:gap-x-18">
      <div className="lg:sticky lg:top-24 lg:self-start">{side}</div>
      <div className="mt-10 min-w-0 space-y-11 lg:mt-1.5">{children}</div>
    </div>
  );
}

/** quiet: a figure of its own follows the title, so the title stays small. */
export function ViewHeader({ title, note, action, quiet = false }: { title: string; note?: React.ReactNode; action?: React.ReactNode; quiet?: boolean }) {
  return (
    <header>
      <div className="flex min-h-9 flex-wrap items-center justify-between gap-x-3 gap-y-2">
        <h1 className={quiet ? "text-[1.15rem] font-semibold tracking-tight" : "font-display text-[2.75rem] leading-[1.04] md:text-[3.25rem]"}>{title}</h1>
        {action}
      </div>
      {note && <p className="text-muted-foreground mt-3 max-w-sm text-pretty">{note}</p>}
    </header>
  );
}

/** Nothing to show yet: a leather object, what would be here, and the way to begin. */
export function Nothing({ art, title, children, action }: { art: ArtIconName; title: string; children?: React.ReactNode; action?: React.ReactNode }) {
  return (
    <div className="flex flex-col items-center px-6 py-6 text-center">
      <ArtIcon name={art} className="mb-3" />
      <p className="text-xl font-semibold tracking-tight">{title}</p>
      {children && <p className="text-muted-foreground mt-1.5 max-w-xs text-pretty">{children}</p>}
      {action && <div className="mt-6">{action}</div>}
    </div>
  );
}

export function DidNotLoad({ what, onRetry }: { what: string; onRetry: () => void }) {
  return (
    <div className="flex flex-col items-start gap-4 py-10" role="alert">
      <p className="font-display text-2xl">{what} did not load.</p>
      <Button variant="outline" size="lg" onClick={onRetry}>
        <RefreshCw /> Try again
      </Button>
    </div>
  );
}

export function Section({ title, action, children }: { title: string; action?: React.ReactNode; children: React.ReactNode }) {
  return (
    <section className="space-y-3">
      <div className="section-head flex min-h-8 items-center justify-between">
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
    <div className="bg-vault focus-within:ring-ring/50 rounded-[1.25rem] px-5 pt-4 pb-3 transition-shadow focus-within:ring-[3px]">
      <Label htmlFor={id} className="justify-center font-normal">
        Amount ({currency})
      </Label>
      <input
        id={id}
        inputMode="decimal"
        value={value}
        onChange={(event) => onChange(event.target.value)}
        placeholder="0.00"
        autoComplete="off"
        className="tabular placeholder:text-foreground/25 w-full bg-transparent text-center text-[3.25rem] big-text:text-[13vw] leading-tight font-semibold tracking-tight outline-none"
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
