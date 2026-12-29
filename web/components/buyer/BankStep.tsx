"use client";

// The bank's "is this you?" step (3-D Secure) when payments run without a
// Stripe publishable key. A payment asks with askBank(); <BankStep />, mounted
// once per page by BuyerShell, shows the dialog and passes the answer on.
import { useEffect, useState, useSyncExternalStore } from "react";
import { AlertCircle, Landmark, Loader2 } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogTitle } from "@/components/ui/dialog";
import { formatMoney, type Money } from "@/lib/money";

export type BankDetails = { amount: Money; payee: string };
type Request = BankDetails & { clientSecret: string; answer: (shown: boolean) => void };

let current: Request | null = null;
let mounted = 0;
const listeners = new Set<() => void>();

function show(request: Request | null) {
  current = request;
  listeners.forEach((notify) => notify());
}

// Resolves true once the buyer has answered, false when nothing could ask them.
export function askBank(clientSecret: string, details: BankDetails): Promise<boolean> {
  if (!mounted) return Promise.resolve(false);
  current?.answer(false);
  return new Promise((resolve) => show({ ...details, clientSecret, answer: resolve }));
}

export function BankStep() {
  const request = useSyncExternalStore(
    (notify) => {
      listeners.add(notify);
      return () => listeners.delete(notify);
    },
    () => current,
    () => null,
  );

  useEffect(() => {
    mounted += 1;
    return () => {
      mounted -= 1;
      current?.answer(false);
      show(null);
    };
  }, []);

  return request && <Challenge key={request.clientSecret} request={request} />;
}

function Challenge({ request }: { request: Request }) {
  const [sending, setSending] = useState<"approve" | "decline" | null>(null);
  const [failed, setFailed] = useState(false);

  async function send(decision: "approve" | "decline") {
    setSending(decision);
    setFailed(false);
    try {
      const response = await fetch("/api/bank-step", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ clientSecret: request.clientSecret, decision }),
      });
      // 409: the payment stopped waiting. Its record says how it ended.
      if (!response.ok && response.status !== 409) throw new Error(String(response.status));
      show(null);
      request.answer(true);
    } catch {
      setFailed(true);
      setSending(null);
    }
  }

  return (
    <Dialog open>
      <DialogContent
        showCloseButton={false}
        // Only an answer closes this: a stray tap must not decline a payment.
        onEscapeKeyDown={(event) => event.preventDefault()}
        onInteractOutside={(event) => event.preventDefault()}
        className="gap-0 overflow-hidden p-0 sm:max-w-sm sm:p-0"
      >
        <div className="flex items-center gap-3 bg-black px-6 py-4 text-white">
          <Landmark className="size-5" aria-hidden />
          <span className="text-sm font-medium">Your bank</span>
          <span className="ml-auto text-xs text-white/60">Test mode</span>
        </div>
        <div className="space-y-5 p-6">
          <div className="space-y-2 text-center">
            <DialogTitle className="text-xl">Is this you?</DialogTitle>
            <DialogDescription>A payment on your card needs your approval.</DialogDescription>
          </div>
          <div className="bg-muted/60 rounded-2xl px-4 py-5 text-center">
            <p className="tabular text-4xl leading-none font-semibold tracking-[-0.035em]">{formatMoney(request.amount)}</p>
            <p className="text-muted-foreground mt-2 truncate text-sm">to {request.payee}</p>
          </div>
          {failed && (
            <Alert variant="destructive">
              <AlertCircle />
              <AlertDescription>Your answer did not get through. Try again.</AlertDescription>
            </Alert>
          )}
          <div className="grid gap-2">
            <Button size="lg" disabled={sending !== null} onClick={() => void send("approve")}>
              {sending === "approve" && <Loader2 className="animate-spin" />}
              Approve payment
            </Button>
            <Button size="lg" variant="ghost" disabled={sending !== null} onClick={() => void send("decline")}>
              {sending === "decline" && <Loader2 className="animate-spin" />}
              Decline
            </Button>
          </div>
        </div>
      </DialogContent>
    </Dialog>
  );
}
