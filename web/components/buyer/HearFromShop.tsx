"use client";

import Link from "next/link";
import { useEffect, useRef, useState } from "react";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import {
  SET_SHOP_CONSENT_MUTATION,
  SHOP_CONSENT_QUERY,
  type SetShopConsentData,
  type SetShopConsentVariables,
  type ShopConsent,
  type ShopConsentData,
} from "@/graphql/shops";
import { graphql } from "@/lib/graphql";

type State = "asking" | "yes" | "no" | "failed" | "saving";

// Asked once per shop, after paying, and never in the way of it. Either answer is kept, so it does not come back.
// The words are what the customer agreed to: change them together with Customers::WORDING in core.
export function HearFromShop({ orderId }: { orderId: string }) {
  const [shop, setShop] = useState<ShopConsent | null>(null);
  const [state, setState] = useState<State>("asking");
  const answer = useRef<HTMLParagraphElement>(null);

  useEffect(() => {
    const controller = new AbortController();
    graphql<ShopConsentData, { orderId: string }>(SHOP_CONSENT_QUERY, { orderId }, { signal: controller.signal })
      .then(({ shopConsent }) => setShop(shopConsent))
      .catch(() => {}); // the payment is what matters here; it can ask next time
    return () => controller.abort();
  }, [orderId]);

  // The button that had focus is gone, so go on from the answer.
  useEffect(() => {
    if (state === "yes") answer.current?.focus({ preventScroll: true });
  }, [state]);

  async function choose(yes: boolean) {
    setState("saving");
    try {
      const { setShopConsent } = await graphql<SetShopConsentData, SetShopConsentVariables>(SET_SHOP_CONSENT_MUTATION, {
        input: { orderId, shared: yes, messages: yes },
      });
      setState(setShopConsent.errors.length ? "failed" : yes ? "yes" : "no");
    } catch {
      setState("failed");
    }
  }

  if (!shop || shop.asked || !shop.canAgree || state === "no") return null;
  const name = shop.merchantName ?? "this shop";
  return (
    <section aria-label={`Hear from ${name}`} className="surface rise-in mb-8 p-5 text-left" data-testid="hear-from-shop">
      {state === "yes" ? (
        <p ref={answer} tabIndex={-1} className="text-sm text-pretty outline-none">
          <span className="font-medium">{name} can now say hello.</span> Change your mind any time in{" "}
          <Link href="/wallet?view=account#shops" className="underline underline-offset-4">
            your account
          </Link>
          .
        </p>
      ) : (
        <>
          <h2 className="font-medium">Hear from {name}?</h2>
          <p className="text-muted-foreground mt-1.5 text-sm text-pretty">
            {name} will see your first name and email, and can send you a message by email or notification, at most one a week. Stop any time.
          </p>
          {state === "failed" && (
            <p role="alert" className="text-destructive mt-3 text-sm">
              That was not saved. Try again.
            </p>
          )}
          <div className="mt-4 flex gap-2">
            <Button className="flex-1" disabled={state === "saving"} onClick={() => void choose(true)}>
              {state === "saving" && <Loader2 className="animate-spin" />}
              Yes, please
            </Button>
            <Button variant="outline" className="flex-1" disabled={state === "saving"} onClick={() => void choose(false)}>
              No thanks
            </Button>
          </div>
        </>
      )}
    </section>
  );
}
