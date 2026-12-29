"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { SignInCard } from "@/components/buyer/SignInCard";
import { GiftFace } from "@/components/gifts/GiftFace";
import { PassOn } from "@/components/gifts/PassOn";
import { ArrowRight, Loader2, Wallet } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { CLAIM_GIFT_CARD_MUTATION, GIFT_CARD_QUERY, type ClaimGiftCardData, type GiftCard, type GiftCardData } from "@/graphql/giftCards";
import { markSignedOut, signedInMark } from "@/lib/buyerSession";
import { giftNote, inFours } from "@/lib/giftCards";
import { GraphQLRequestError, graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { MoveError } from "../../wallet/parts";

// A gift card as whoever has its address sees it. Saving it to a wallet makes it theirs alone.
export function OpenCard({ card: seen }: { card: GiftCard }) {
  const [card, setCard] = useState(seen);
  const [signIn, setSignIn] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const saved = useRef<HTMLHeadingElement>(null);
  const [justSaved, setJustSaved] = useState(false);
  const { code } = seen;

  // The server read it as anyone would. Whoever saved it sees more.
  useEffect(() => {
    if (!signedInMark()) return;
    const controller = new AbortController();
    graphql<GiftCardData, { code: string }>(GIFT_CARD_QUERY, { code }, { signal: controller.signal })
      .then(({ giftCard }) => giftCard && setCard(giftCard))
      .catch(() => {}); // what anyone sees stands
    return () => controller.abort();
  }, [code]);

  useEffect(() => {
    if (justSaved) saved.current?.focus({ preventScroll: true });
  }, [justSaved]);

  const save = useCallback(async () => {
    if (!signedInMark()) return setSignIn(true);
    setSignIn(false);
    setBusy(true);
    setError(null);
    try {
      const { claimGiftCard: answer } = await graphql<ClaimGiftCardData, { input: { code: string } }>(CLAIM_GIFT_CARD_MUTATION, { input: { code } });
      if (answer.giftCard) {
        setCard(answer.giftCard);
        setJustSaved(true);
      } else setError(answer.errors[0]?.message ?? "That did not go through. Try again.");
    } catch (reason) {
      if (reason instanceof GraphQLRequestError && reason.code === "UNAUTHENTICATED") {
        markSignedOut();
        setSignIn(true);
      } else setError(reason instanceof Error ? reason.message : "That did not go through. Try again.");
    } finally {
      setBusy(false);
    }
  }, [code]);

  const usable = card.state === "READY";
  return (
    <div className="space-y-4">
      <GiftFace shop={card.merchantName} amount={card.left && card.state !== "CANCELLED" ? formatMoney(card.left) : null} note={giftNote(card)} fromName={card.fromName} toName={card.toName} message={card.message} />
      {card.yours && usable ? (
        <section className="surface space-y-4 p-6">
          <div>
            <h2 ref={saved} tabIndex={-1} className="font-display text-2xl outline-none">
              It is in your wallet
            </h2>
            <p className="text-muted-foreground mt-1.5 text-sm text-pretty">Pay at {card.merchantName} with jwallet and it is used first. Whatever you do not spend waits for next time.</p>
          </div>
          <Button asChild size="xl" className="w-full">
            <Link href="/wallet">
              Go to your wallet <ArrowRight />
            </Link>
          </Button>
        </section>
      ) : usable && signIn ? (
        <SignInCard title="Sign in to save it" guest={false} onSignedIn={() => void save()} />
      ) : usable ? (
        <section className="surface space-y-5 p-6">
          <div className="space-y-3">
            <MoveError message={error} />
            <Button type="button" size="xl" className="w-full" disabled={busy} aria-busy={busy} onClick={() => void save()}>
              {busy ? <Loader2 className="animate-spin" /> : <Wallet />} Save to your wallet
            </Button>
            <p className="text-muted-foreground text-center text-sm text-pretty">Until you do, anyone with this link can spend it.</p>
          </div>
          <div className="space-y-3 border-t pt-5">
            <h2 className="text-sm font-medium">Or use it without an account</h2>
            <p className="text-muted-foreground text-sm text-pretty">When you pay at {card.merchantName}, choose “Add a code or gift card” and type this:</p>
            <p className="tabular bg-muted/60 big-text:text-lg rounded-2xl px-3 py-4 text-center text-xl font-semibold tracking-[0.08em]" data-testid="gift-code">
              {inFours(code)}
            </p>
            <PassOn text={`A gift card for ${card.merchantName}`} url={code} label="Copy the code" share={false} />
          </div>
        </section>
      ) : (
        <Button asChild size="xl" variant="outline" className="w-full">
          <Link href="/wallet">Go to your wallet</Link>
        </Button>
      )}
    </div>
  );
}
