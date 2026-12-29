"use client";

import { useEffect, useRef, useState } from "react";
import { Checkout, type Around } from "@/app/(buyer)/checkout/[orderId]/Checkout";
import type { PaymentLink } from "@/graphql/paymentLinks";

// Speaks to public/embed/v1.js on the shop's page, and only to the address that page said it has.
function parentOrigin(): string | null {
  try {
    const { protocol, origin } = new URL(new URLSearchParams(window.location.search).get("parent") ?? "");
    return protocol === "https:" || protocol === "http:" ? origin : null;
  } catch {
    return null;
  }
}

function tell(message: Record<string, unknown>) {
  const origin = parentOrigin();
  if (origin && window.parent !== window) window.parent.postMessage({ jwallet: 1, ...message }, origin);
}

const close = () => tell({ type: "close" });

// Fills a window on somebody else's page: says how tall it is, and lets Escape close it from in here too.
export function EmbedFrame({ children }: { children: React.ReactNode }) {
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const element = box.current!;
    const size = new ResizeObserver(() => tell({ type: "size", height: element.offsetHeight }));
    size.observe(element);
    tell({ type: "ready" });
    // A menu or a dialog of ours that Escape closes keeps it to itself.
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape" && !event.defaultPrevented && !document.querySelector("[role=dialog],[role=menu]")) close();
    };
    window.addEventListener("keydown", onKey);
    return () => {
      size.disconnect();
      window.removeEventListener("keydown", onKey);
    };
  }, []);
  return (
    <div
      ref={box}
      className="*:data-[slot=card]:rounded-none *:data-[slot=card]:shadow-none *:data-[slot=card]:ring-0 [&_#checkout-title]:pr-12"
    >
      {children}
    </div>
  );
}

export function EmbeddedCheckout(props: { orderId: string } | { link: PaymentLink }) {
  const [around] = useState<Around>(() => ({
    busy: (busy) => tell({ type: "busy", busy }),
    paid: ({ id, amount, merchantReference }) =>
      tell({
        type: "paid",
        payment: { order: id, amount: Number(amount.amountMinor), currency: amount.currency.toLowerCase(), reference: merchantReference ?? null },
      }),
    done: close,
  }));
  return <Checkout {...props} around={around} />;
}
