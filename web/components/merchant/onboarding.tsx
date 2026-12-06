"use client";

import { AlertCircle, ArrowRight, Loader2 } from "@/components/icons";
import { useActionState, useState } from "react";
import { startOnboarding } from "@/app/(merchant)/dashboard/actions";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";

export function OnboardingButton({ submitted, label }: { submitted: boolean; label: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useActionState(startOnboarding, null);
  const form = (
    <form action={action} className="grid gap-4">
      <input type="hidden" name="submitted" value={submitted ? "1" : "0"} />
      {!submitted && (
        <>
          <div className="grid gap-2">
            <Label htmlFor="legal-name">Legal business name</Label>
            <Input id="legal-name" name="legalName" required />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="support-email">Support email</Label>
            <Input id="support-email" name="supportEmail" type="email" required />
          </div>
        </>
      )}
      {state && !state.ok && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertDescription>{state.error}</AlertDescription>
        </Alert>
      )}
      <DialogFooter>
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Continue to Stripe <ArrowRight />
        </Button>
      </DialogFooter>
    </form>
  );
  return (
    <Dialog open={open} onOpenChange={(next) => !pending && setOpen(next)}>
      <DialogTrigger asChild>
        <Button size="sm">{label}</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Verify your business</DialogTitle>
          <DialogDescription>
            Stripe&apos;s sandbox onboarding collects the rest. You come back here when it is done.
          </DialogDescription>
        </DialogHeader>
        {form}
      </DialogContent>
    </Dialog>
  );
}
