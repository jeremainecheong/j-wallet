"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { ArrowRight, Gift, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { BOUGHT_GIFT_CARD_QUERY, type BoughtGiftCard, type BoughtGiftCardData } from "@/graphql/giftCards";
import { giftToken } from "@/lib/buyerSession";
import { graphql } from "@/lib/graphql";
import { formatMoney } from "@/lib/money";
import { PassOn } from "./PassOn";

const RETRY_MS = 700;
const TRIES = 20;

// On the paid screen of a gift card: the card itself, to pass on. It works once jwallet has the payment on record, a moment
// after the card was charged.
export function GiftReady({ orderId }: { orderId: string }) {
  const [card, setCard] = useState<BoughtGiftCard | null>(null);
  const [gaveUp, setGaveUp] = useState(false);
  useEffect(() => {
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const read = async (tries: number) => {
      const found = await graphql<BoughtGiftCardData, { orderId: string; token: string | null }>(BOUGHT_GIFT_CARD_QUERY, { orderId, token: giftToken(orderId) }).catch(() => null);
      if (stopped) return;
      if (found?.boughtGiftCard?.code) return setCard(found.boughtGiftCard);
      // Bought somewhere else: only the email has it.
      if ((found && !found.boughtGiftCard) || tries >= TRIES) return setGaveUp(true);
      timer = setTimeout(() => void read(tries + 1), RETRY_MS);
    };
    void read(1);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [orderId]);

  if (!card?.code) {
    return (
      <section className="bg-vault flex items-center gap-3 rounded-[1.25rem] p-5 text-left" role="status">
        {gaveUp ? <Gift className="size-5 shrink-0" aria-hidden /> : <Loader2 className="size-5 shrink-0 animate-spin" aria-hidden />}
        {gaveUp ? "The gift card is in the email with your receipt." : "Getting the gift card ready"}
      </section>
    );
  }
  const url = `${window.location.origin}/g/${card.code}`;
  const whom = card.toName || "whoever it is for";
  return (
    <section aria-labelledby="gift-ready" className="bg-vault rise-in space-y-4 rounded-[1.25rem] p-5 text-left md:p-6" data-testid="gift-ready">
      <div className="flex items-start gap-3">
        <Gift className="mt-0.5 size-6 shrink-0" aria-hidden />
        <div className="min-w-0">
          <h2 id="gift-ready" className="text-lg font-semibold tracking-tight">
            Your {formatMoney(card.value)} gift card is ready
          </h2>
          <p className="text-muted-foreground mt-0.5 text-pretty break-words">
            {card.toEmail ? `It is on its way to ${card.toEmail}. You can send it yourself as well.` : `Send it to ${whom}. Anyone who opens it can spend it, so share it with nobody else.`}
          </p>
        </div>
      </div>
      <PassOn text={`A gift card for ${card.merchantName}`} url={url} />
      <Button asChild variant="ghost" className="w-full">
        <Link href={`/g/${card.code}`}>
          See the card <ArrowRight />
        </Link>
      </Button>
    </section>
  );
}
