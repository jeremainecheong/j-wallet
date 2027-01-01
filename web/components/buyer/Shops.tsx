"use client";

import { useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { ShopMark } from "@/components/brand/ShopMark";
import { Button } from "@/components/ui/button";
import { Switch } from "@/components/ui/switch";
import { SET_SHOP_CONSENT_MUTATION, SHOPS_QUERY, type SetShopConsentData, type SetShopConsentVariables, type ShopConsent, type ShopsData } from "@/graphql/shops";
import { graphql } from "@/lib/graphql";

// The shops that see who the buyer is, each with its own way out. Shows nothing until there is one.
export function Shops() {
  const [shops, setShops] = useState<ShopConsent[]>([]);
  const [busy, setBusy] = useState<string | null>(null);
  const section = useRef<HTMLElement>(null);

  useEffect(() => {
    const controller = new AbortController();
    graphql<ShopsData>(SHOPS_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) => setShops(viewer?.shops ?? []))
      .catch(() => {}); // the rest of the account page does not depend on it
    return () => controller.abort();
  }, []);

  // The list arrives after the page, too late for the browser to go to #shops by itself.
  const loaded = shops.length > 0;
  useEffect(() => {
    if (loaded && window.location.hash === "#shops") section.current?.scrollIntoView({ block: "center" });
  }, [loaded]);

  async function change({ merchantId, merchantName }: ShopConsent, shared: boolean, messages: boolean) {
    setBusy(merchantId);
    try {
      const { setShopConsent } = await graphql<SetShopConsentData, SetShopConsentVariables>(SET_SHOP_CONSENT_MUTATION, {
        input: { merchantId, shared, messages },
      });
      const saved = setShopConsent.shop;
      if (!saved) return void toast.error(setShopConsent.errors[0]?.message ?? "Could not save that. Try again.");
      setShops((now) => (saved.shared ? now.map((shop) => (shop.merchantId === merchantId ? saved : shop)) : now.filter((shop) => shop.merchantId !== merchantId)));
      if (!saved.shared) toast.success(`${merchantName ?? "The shop"} no longer sees who you are`);
    } catch {
      toast.error("Could not reach jwallet. Check your connection and try again.");
    } finally {
      setBusy(null);
    }
  }

  if (!loaded) return null;
  return (
    <section ref={section} id="shops" className="space-y-2.5" aria-labelledby="shops-title">
      <h2 id="shops-title" className="text-muted-foreground pl-4 text-xs font-semibold tracking-[0.12em] uppercase">
        Shops
      </h2>
      <div className="surface divide-y px-4" data-testid="shops">
        {shops.map((shop) => {
          const name = shop.merchantName ?? "A shop";
          return (
            <div key={shop.merchantId} className="py-3.5">
              <label className="flex cursor-pointer items-center gap-3">
                <ShopMark name={name} className="size-9 text-sm" />
                <span className="min-w-0 flex-1">
                  <span className="block truncate text-sm font-medium">{name}</span>
                  <span className="text-muted-foreground block text-sm">{shop.messages ? "Can write to you, at most once a week" : "Does not write to you"}</span>
                </span>
                <Switch checked={shop.messages} disabled={busy !== null} aria-label={`Messages from ${name}`} onCheckedChange={(next) => void change(shop, true, next)} />
              </label>
              <Button variant="link" size="sm" className="text-muted-foreground mt-1 h-auto min-h-7 px-0 py-1 pl-12 text-left whitespace-normal" disabled={busy !== null} onClick={() => void change(shop, false, false)}>
                Stop sharing my name and email
              </Button>
            </div>
          );
        })}
        <p className="text-muted-foreground py-3.5 text-xs text-pretty">These shops see your first name and email. Any other shop sees your visits, not who you are.</p>
      </div>
    </section>
  );
}
