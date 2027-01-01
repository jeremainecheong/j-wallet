"use client";

import { publishStore } from "@/app/(merchant)/dashboard/store/actions";
import { Form } from "@/components/Form";
import { Loader2 } from "@/components/icons";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";

export function PublishButton({ open, ready }: { open: boolean; ready: boolean }) {
  const [state, action, pending] = useToastAction(publishStore, open ? "Your store is closed to customers" : "Your store is open");
  return (
    <Form action={action}>
      <input type="hidden" name="published" value={String(!open)} />
      <Button type="submit" variant={open ? "outline" : "default"} size="lg" disabled={pending || (!open && !ready)}>
        {pending && <Loader2 className="animate-spin" />}
        {open ? "Close the store" : "Open the store"}
      </Button>
      {state && !state.ok && (
        <p role="alert" className="mt-2 max-w-60 text-sm">
          {state.error}
        </p>
      )}
    </Form>
  );
}
