"use client";

import { useRouter } from "next/navigation";
import { startTransition, useState } from "react";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { ACCEPT_QUOTE_MUTATION, DECLINE_QUOTE_MUTATION, type AcceptQuoteData, type DeclineQuoteData } from "@/graphql/invoices";
import { graphql } from "@/lib/graphql";
import { Panel } from "./Panel";

// Accepting takes a name, because it is a promise to pay, and leads straight to the invoice. Declining asks once more.
export function AnswerQuote({ code, title, total, until, deposit }: { code: string; title: string; total: string; until: string; deposit: string | null }) {
  const router = useRouter();
  const [name, setName] = useState("");
  const [busy, setBusy] = useState<"accept" | "decline" | null>(null);
  const [declining, setDeclining] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const answer = async (which: "accept" | "decline", ask: () => Promise<{ errors: { message: string }[]; done: () => void }>) => {
    setBusy(which);
    setProblem(null);
    try {
      const { errors, done } = await ask();
      // Busy until what comes next is there, so nobody answers twice.
      if (!errors[0])
        return startTransition(() => {
          done();
          setBusy(null);
        });
      setProblem(errors[0].message);
      router.refresh();
    } catch (error) {
      setProblem(error instanceof Error ? error.message : "Something went wrong. Try again.");
    }
    setBusy(null);
  };
  const accept = () =>
    answer("accept", async () => {
      const { acceptQuote } = await graphql<AcceptQuoteData, { input: { code: string; name: string } }>(ACCEPT_QUOTE_MUTATION, { input: { code, name: name.trim() } });
      return { errors: acceptQuote.errors, done: () => router.replace(`/i/${acceptQuote.invoice?.code ?? code}`) };
    });
  const decline = () =>
    answer("decline", async () => {
      const { declineQuote } = await graphql<DeclineQuoteData, { input: { code: string } }>(DECLINE_QUOTE_MUTATION, { input: { code } });
      return { errors: declineQuote.errors, done: () => router.refresh() };
    });

  return (
    <Panel title={title} headline={total} lead={`Open until ${until}. Accept it and you get the invoice${deposit ? `, with a deposit of ${deposit} to pay first` : ""}.`}>
      <form
        className="space-y-5"
        onSubmit={(event) => {
          event.preventDefault();
          void accept();
        }}
      >
        <div className="space-y-2">
          <Label htmlFor="accept-name">Your name</Label>
          <Input id="accept-name" value={name} onChange={(event) => setName(event.target.value)} autoComplete="name" maxLength={80} required disabled={busy !== null} className="h-13 text-base" />
        </div>
        {problem && (
          <Alert variant="destructive">
            <AlertCircle />
            <AlertDescription>{problem}</AlertDescription>
          </Alert>
        )}
        <Button type="submit" size="xl" className="w-full" disabled={busy !== null}>
          {busy === "accept" && <Loader2 className="animate-spin" />} Accept quote
        </Button>
        {declining ? (
          <div className="flex gap-2" role="group" aria-label="Decline this quote?">
            <Button type="button" variant="outline" size="lg" className="flex-1" disabled={busy !== null} onClick={() => setDeclining(false)}>
              Keep it open
            </Button>
            <Button type="button" variant="destructive" size="lg" className="flex-1" disabled={busy !== null} onClick={() => void decline()}>
              {busy === "decline" && <Loader2 className="animate-spin" />} Yes, decline
            </Button>
          </div>
        ) : (
          <Button type="button" variant="outline" size="xl" className="w-full" disabled={busy !== null} onClick={() => setDeclining(true)}>
            Decline
          </Button>
        )}
      </form>
    </Panel>
  );
}
