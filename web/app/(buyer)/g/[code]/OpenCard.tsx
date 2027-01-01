"use client";

import Link from "next/link";
import { useCallback, useEffect, useRef, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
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
  const title = useRef<HTMLHeadingElement>(null);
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
    if (justSaved) title.current?.focus({ preventScroll: true });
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
  const worth = card.left && card.state !== "CANCELLED" ? formatMoney(card.left) : null;
  const mine = card.yours && usable;
  return (
    <div className="grid items-start gap-x-16 gap-y-9 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
      <GiftFace shop={card.merchantName} amount={worth} fromName={card.fromName} toName={card.toName} message={card.message} opening={seen.state === "READY" && !seen.yours} className="max-lg:order-2" />
      <div className="contents lg:block">
        <div className="max-lg:order-1">
          {usable && !mine && <ArtIcon name="gift" className="pop-in mb-5 size-28 md:size-36" />}
          <h1 ref={title} tabIndex={-1} className="font-display text-[2.35rem] leading-[0.94] text-balance break-words outline-none md:text-[3.25rem]">
            {mine ? "It is in your wallet" : usable && card.fromName && worth ? `${card.fromName} sent you ${worth}` : `A gift card for ${card.merchantName}`}
          </h1>
          <p className="text-muted-foreground mt-3 text-lg text-pretty">
            {mine ? `Pay at ${card.merchantName} with jwallet and it is used first. Whatever you do not spend waits for next time.` : giftNote(card)}
          </p>
        </div>
        <div className="max-lg:order-3 lg:mt-8">
          {mine ? (
            <Button asChild size="xl" className="w-full">
              <Link href="/wallet">
                Go to your wallet <ArrowRight />
              </Link>
            </Button>
          ) : usable && signIn ? (
            <SignInCard plain title="Sign in to save it" guest={false} onSignedIn={() => void save()} />
          ) : usable ? (
            <>
              <div className="space-y-3">
                <MoveError message={error} />
                <Button type="button" size="xl" className="w-full" disabled={busy} aria-busy={busy} onClick={() => void save()}>
                  {busy ? <Loader2 className="animate-spin" /> : <Wallet />} Save it to your wallet
                </Button>
                <p className="text-muted-foreground text-pretty">Until you do, anyone with this link can spend it.</p>
              </div>
              <div className="mt-8 space-y-3 border-t pt-7">
                <h2 className="text-lg font-semibold tracking-tight">Or use it without an account</h2>
                <p className="text-muted-foreground text-pretty">When you pay at {card.merchantName}, choose “Add a code or gift card” and type this:</p>
                <p className="tabular bg-vault big-text:text-lg rounded-[0.875rem] px-3 py-5 text-center text-xl font-semibold tracking-[0.08em]" data-testid="gift-code">
                  {inFours(code)}
                </p>
                <PassOn text={`A gift card for ${card.merchantName}`} url={code} label="Copy the code" share={false} />
              </div>
            </>
          ) : (
            <Button asChild size="xl" variant="outline" className="w-full">
              <Link href="/wallet">Go to your wallet</Link>
            </Button>
          )}
        </div>
      </div>
    </div>
  );
}
