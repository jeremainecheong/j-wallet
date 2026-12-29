"use client";

import { sellGiftCards } from "@/app/(merchant)/dashboard/gift-cards/actions";
import { Form } from "@/components/Form";
import { Gift, Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";

// Starts or stops selling. Cards already sold go on working.
export function SellSwitch({ enabled }: { enabled: boolean }) {
  const [state, send, pending] = useToastAction(sellGiftCards, (shop) => (shop.enabled ? "Your gift cards are on sale" : "You no longer sell gift cards"));
  return (
    <Form action={send} className="grid gap-3">
      <input type="hidden" name="enabled" value={String(!enabled)} />
      <Button type="submit" size={enabled ? "default" : "lg"} variant={enabled ? "outline" : "default"} disabled={pending}>
        {pending ? <Loader2 className="animate-spin" /> : enabled ? null : <Gift />}
        {enabled ? "Stop selling" : "Sell gift cards"}
      </Button>
      <FormError state={state} />
    </Form>
  );
}
