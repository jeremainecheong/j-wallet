"use client";

import { Form } from "@/components/Form";
import { AlertCircle, ArrowRight, Loader2 } from "@/components/icons";
import { useEffect, useState } from "react";
import { startOnboarding } from "@/app/(merchant)/dashboard/actions";
import { useFreshen } from "@/components/shell/useFreshen";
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
import { useAction } from "@/lib/reach";

// The verdict lands moments after the merchant comes back from the hosted
// page: look again a few times, further apart, then leave it to a reload.
export function RefreshWhileChecking() {
  const freshen = useFreshen();
  useEffect(() => {
    const timers = [1000, 3000, 7000, 15_000].map((ms) => setTimeout(freshen, ms));
    return () => timers.forEach(clearTimeout);
  }, [freshen]);
  return null;
}

export function OnboardingButton({ submitted, label }: { submitted: boolean; label: string }) {
  const [open, setOpen] = useState(false);
  const [state, action, pending] = useAction(startOnboarding);
  const form = (
    <Form action={action} className="grid gap-4">
      <input type="hidden" name="submitted" value={submitted ? "1" : "0"} />
      {!submitted && (
        <>
          <div className="grid gap-2">
            <Label htmlFor="legal-name">Legal business name</Label>
            <Input id="legal-name" name="legalName" autoComplete="organization" required />
          </div>
          <div className="grid gap-2">
            <Label htmlFor="support-email">Email buyers can write to</Label>
            <Input id="support-email" name="supportEmail" type="email" autoComplete="email" required />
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
          Continue <ArrowRight />
        </Button>
      </DialogFooter>
    </Form>
  );
  return (
    <Dialog open={open} onOpenChange={(next) => !pending && setOpen(next)}>
      <DialogTrigger asChild>
        <Button size="sm">{label}</Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Set up payouts</DialogTitle>
          <DialogDescription>
            Two answers here, then a short secure form for your bank details. You come back here when it is done.
          </DialogDescription>
        </DialogHeader>
        {form}
      </DialogContent>
    </Dialog>
  );
}
