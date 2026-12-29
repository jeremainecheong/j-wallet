"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { ANSWER_SHOP_MESSAGES_MUTATION, type AnswerShopMessagesData, type AnswerShopMessagesVariables } from "@/graphql/shops";
import { graphql } from "@/lib/graphql";

type State = { kind: "working" } | { kind: "done"; shop: string; messages: boolean } | { kind: "failed"; message: string; again: boolean };

// The tap in the email was the decision, so this page acts on it at once and offers the way back.
export function StopMessages({ code }: { code: string }) {
  const [state, setState] = useState<State>({ kind: "working" });
  const started = useRef(false);

  const answer = useCallback(
    async (messages: boolean) => {
      setState({ kind: "working" });
      try {
        const { answerShopMessages: result } = await graphql<AnswerShopMessagesData, AnswerShopMessagesVariables>(ANSWER_SHOP_MESSAGES_MUTATION, {
          input: { code, messages },
        });
        const error = result.errors[0];
        if (error) setState({ kind: "failed", message: error.message, again: error.code !== "NOT_FOUND" });
        else setState({ kind: "done", shop: result.merchantName ?? "This shop", messages: result.messages ?? messages });
      } catch {
        setState({ kind: "failed", message: "We could not reach jwallet, so nothing has changed yet.", again: true });
      }
    },
    [code],
  );

  useEffect(() => {
    if (started.current) return;
    started.current = true;
    void Promise.resolve().then(() => answer(false));
  }, [answer]);

  return (
    <div className="surface flex min-h-96 flex-col items-center justify-center px-6 py-12 text-center" aria-live="polite">
      {state.kind === "working" ? (
        <Loader2 className="text-muted-foreground size-8 animate-spin" aria-label="Saving" />
      ) : state.kind === "failed" ? (
        <>
          <ArtIcon name="lost" className="mb-4 size-28" />
          <h1 className="font-display text-2xl">{state.again ? "That did not work" : "This link has ended"}</h1>
          <p className="text-muted-foreground mt-2 max-w-xs text-pretty">{state.message}</p>
          {state.again ? (
            <Button className="mt-6" onClick={() => void answer(false)}>
              Try again
            </Button>
          ) : (
            <Button asChild variant="outline" className="mt-6">
              <Link href="/wallet?view=account#shops">Shops in your account</Link>
            </Button>
          )}
        </>
      ) : (
        <>
          <ArtIcon name="mail" className="mb-4 size-28" />
          <h1 className="font-display text-2xl text-balance">
            {state.messages ? `${state.shop} can write to you again` : `No more messages from ${state.shop}`}
          </h1>
          <p className="text-muted-foreground mt-2 max-w-xs text-pretty">
            {state.messages ? "At most once a week, and every message has the same way out." : "Receipts and refunds still reach you. Those come from jwallet."}
          </p>
          <Button variant="outline" className="mt-6" onClick={() => void answer(!state.messages)}>
            {state.messages ? "Stop messages" : "Undo"}
          </Button>
        </>
      )}
    </div>
  );
}
