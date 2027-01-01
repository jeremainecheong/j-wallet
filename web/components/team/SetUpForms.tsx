"use client";

import { useActionState } from "react";
import { acceptInvite, setUp } from "@/app/(account)/actions";
import { Form } from "@/components/Form";
import { ShopMark } from "@/components/brand/ShopMark";
import { Loader2 } from "@/components/icons";
import { FormError, useRequestKey } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { roleLabel } from "@/lib/team/roles";
import type { Invite } from "@/lib/team/types";

export function SetUpForm({ askName, askBusiness }: { askName: boolean; askBusiness: boolean }) {
  const [state, submit, pending] = useActionState(setUp, null);
  const action = useRequestKey(state, submit);
  return (
    <Form action={action} className="space-y-4">
      {askName && (
        <div className="grid gap-2">
          <Label htmlFor="your-name">Your name</Label>
          <Input id="your-name" name="name" autoComplete="name" maxLength={100} className="h-13 text-base" autoFocus required />
        </div>
      )}
      {askBusiness && (
        <div className="grid gap-2">
          <Label htmlFor="business-name">Business name</Label>
          <Input id="business-name" name="business" autoComplete="organization" maxLength={100} className="h-13 text-base" autoFocus={!askName} required />
          <p className="text-muted-foreground text-xs">Buyers see this at checkout. You can change it later.</p>
        </div>
      )}
      <FormError state={state} />
      <Button type="submit" size="xl" className="w-full" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        {askBusiness ? "Open my business" : "Continue"}
      </Button>
    </Form>
  );
}

export function JoinRow({ invite }: { invite: Invite }) {
  const [state, action, pending] = useActionState(acceptInvite, null);
  const business = invite.organisation_name ?? "a team";
  return (
    <Form action={action} className="space-y-3">
      <input type="hidden" name="inviteId" value={invite.id} />
      <div className="flex items-center gap-3">
        <ShopMark name={business} />
        <div className="min-w-0 flex-1">
          <p className="truncate font-medium">{business}</p>
          <p className="text-muted-foreground truncate text-sm">
            {roleLabel(invite.role)}
            {invite.inviter && `, invited by ${invite.inviter}`}
          </p>
        </div>
        <Button type="submit" disabled={pending} aria-label={`Join ${business}`}>
          {pending && <Loader2 className="animate-spin" />}
          Join
        </Button>
      </div>
      <FormError state={state} />
    </Form>
  );
}

export function JoinButton({ inviteId, business }: { inviteId: string; business: string }) {
  const [state, action, pending] = useActionState(acceptInvite, null);
  return (
    <Form action={action} className="space-y-4">
      <input type="hidden" name="inviteId" value={inviteId} />
      <FormError state={state} />
      <Button type="submit" size="xl" className="w-full" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        Join {business}
      </Button>
    </Form>
  );
}
