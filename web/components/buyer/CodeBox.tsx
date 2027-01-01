"use client";

import { useEffect, useId, useRef, useState } from "react";
import { Loader2, Tag, X } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import type { OrderDiscount } from "@/graphql/checkout";
import { formatMoney } from "@/lib/money";

// A discount code or a gift card at checkout: a quiet line until someone has one to type, then what a discount took off.
// What is on gift cards shows in PaidAhead.
// onApply and onRemove answer with what went wrong, or null.
export function CodeBox({
  discount,
  disabled,
  onApply,
  onRemove,
}: {
  discount: OrderDiscount | null;
  disabled: boolean;
  onApply: (code: string) => Promise<string | null>;
  onRemove: () => Promise<string | null>;
}) {
  const id = useId();
  const [open, setOpen] = useState(false);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const field = useRef<HTMLInputElement>(null);
  const add = useRef<HTMLButtonElement>(null);
  const applied = useRef<HTMLDivElement>(null);
  // The button that had focus is gone after a change, so carry on from what replaced it.
  const moved = useRef(false);
  useEffect(() => {
    if (!moved.current || busy) return;
    moved.current = false;
    (field.current ?? applied.current ?? add.current)?.focus();
  }, [discount, open, busy]);

  const run = async (change: () => Promise<string | null>, after: () => void) => {
    if (busy || disabled) return;
    setBusy(true);
    setProblem(null);
    const went = await change();
    moved.current = true;
    setProblem(went);
    if (!went) after();
    setBusy(false);
  };

  return (
    <div className="space-y-3">
      {discount && (
        <div ref={applied} tabIndex={-1} role="status" className="bg-card flex items-center gap-3 rounded-[0.875rem] py-2 pr-2 pl-4 outline-none" data-testid="code-applied">
          <Tag className="size-5 shrink-0" aria-hidden />
          <p className="min-w-0 flex-1 text-sm">
            <span className="font-medium break-all">{discount.code}</span>
            <span className="text-muted-foreground block">{formatMoney(discount.amount)} off</span>
          </p>
          <Button type="button" variant="ghost" size="icon" className="size-11 rounded-full" disabled={busy || disabled} aria-label={`Remove ${discount.code}`} onClick={() => void run(onRemove, () => setOpen(false))}>
            {busy ? <Loader2 className="animate-spin" /> : <X />}
          </Button>
        </div>
      )}
      {open ? (
        <form
          className="space-y-2"
          onSubmit={(event) => {
            event.preventDefault();
            void run(
              () => onApply(code.trim()),
              () => {
                setCode("");
                setOpen(false);
              },
            );
          }}
        >
          <label htmlFor={`${id}-code`} className="text-sm font-medium">
            Code or gift card
          </label>
          <div className="flex gap-2">
            <Input
              ref={field}
              id={`${id}-code`}
              value={code}
              onChange={(event) => {
                setCode(event.target.value.toUpperCase());
                setProblem(null);
              }}
              maxLength={40}
              autoComplete="off"
              autoCapitalize="characters"
              spellCheck={false}
              enterKeyHint="done"
              readOnly={busy}
              aria-invalid={problem !== null || undefined}
              aria-describedby={problem ? id : undefined}
              className="h-12 min-w-0 flex-1"
            />
            <Button type="submit" variant="outline" className="h-12 px-6" disabled={busy || disabled || !code.trim()}>
              {busy && <Loader2 className="animate-spin" />} Apply
            </Button>
          </div>
        </form>
      ) : (
        <Button
          ref={add}
          type="button"
          variant="link"
          className="text-foreground h-9 px-0 text-base underline has-[>svg]:px-0"
          disabled={disabled}
          onClick={() => {
            moved.current = true;
            setOpen(true);
          }}
        >
          {discount ? "Add a gift card" : "Add a code or gift card"}
        </Button>
      )}
      {problem && <Problem id={id}>{problem}</Problem>}
    </div>
  );
}

const Problem = ({ id, children }: { id: string; children: string }) => (
  <p id={id} role="alert" className="text-destructive text-sm">
    {children}
  </p>
);
