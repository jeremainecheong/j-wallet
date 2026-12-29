"use client";

import { useActionState } from "react";
import { openPortal } from "@/app/(merchant)/dashboard/billing/actions";
import { Form } from "@/components/Form";
import { CreditCard, Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";

export function PortalButton({ label, variant }: { label: string; variant?: "vault" | "outline" }) {
  const [state, action, pending] = useActionState(openPortal, null);
  return (
    <Form action={action} className="grid gap-2">
      <Button type="submit" variant={variant} disabled={pending} className="w-fit">
        {pending ? <Loader2 className="animate-spin" /> : <CreditCard />}
        {label}
      </Button>
      <FormError state={state} />
    </Form>
  );
}
