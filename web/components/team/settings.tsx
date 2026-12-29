"use client";

import { useActionState } from "react";
import { renameBusiness, renameMe, signOutDevice, signOutEverywhere } from "@/app/(merchant)/dashboard/teamActions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { useToastAction } from "./useToastAction";

export function NameForm({ kind, name }: { kind: "business" | "you"; name: string }) {
  const [state, action, pending] = useToastAction(kind === "business" ? renameBusiness : renameMe, "Saved");
  const id = `rename-${kind}`; // not the ids of the set-up form, which Next.js may keep in the page, hidden
  return (
    <Form action={action} className="grid gap-3">
      <Label htmlFor={id}>{kind === "business" ? "Business name" : "Your name"}</Label>
      <div className="flex gap-2">
        {/* key: a saved name becomes the field's new starting point */}
        <Input key={name} id={id} name="name" defaultValue={name} maxLength={100} autoComplete={kind === "business" ? "organization" : "name"} required />
        <Button type="submit" variant="outline" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Save
        </Button>
      </div>
      <FormError state={state} />
    </Form>
  );
}

export function SignOutDeviceButton({ deviceId, device }: { deviceId: string; device: string }) {
  const [state, action, pending] = useToastAction(signOutDevice, `${device} is signed out`);
  return (
    <Form action={action} className="flex items-center gap-2">
      <input type="hidden" name="deviceId" value={deviceId} />
      {state && !state.ok && <span className="text-destructive text-xs">{state.error}</span>}
      <Button type="submit" size="sm" variant="outline" disabled={pending} aria-label={`Sign out ${device}`}>
        {pending && <Loader2 className="animate-spin" />}
        Sign out
      </Button>
    </Form>
  );
}

export function SignOutEverywhereButton() {
  const [state, action, pending] = useActionState(signOutEverywhere, null);
  return (
    <Form action={action} className="grid gap-2">
      <FormError state={state} />
      <Button type="submit" size="sm" variant="outline" className="w-fit" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />}
        Sign out everywhere
      </Button>
    </Form>
  );
}
