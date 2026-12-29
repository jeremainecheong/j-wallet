"use client";

import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useState } from "react";
import { saveReportEmails } from "@/app/(merchant)/dashboard/reports/actions";
import { Form } from "@/components/Form";
import { Loader2, Mail } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import type { ReportEmails } from "@/lib/reports/types";

const CHOICES = [
  ["day", "Every morning", "Yesterday, next to the same weekday before"],
  ["week", "Every Monday", "The week before, and its best day"],
  ["month", "On the first of the month", "The month before, with the sales tax to put aside"],
] as const;

// The figures come to the owner instead of the other way around. The link in each email leads back here, with ?emails=1.
export function EmailMe({ emails }: { emails: ReportEmails }) {
  const router = useRouter();
  const pathname = usePathname();
  const query = useSearchParams();
  const asked = query.has("emails");
  const [open, setOpen] = useState(asked);
  const show = (next: boolean) => {
    setOpen(next);
    if (next || !asked) return;
    const rest = new URLSearchParams(query);
    rest.delete("emails");
    router.replace(rest.size ? `${pathname}?${rest}` : pathname, { scroll: false });
  };
  const [state, action, pending] = useToastAction(async (previous, form) => {
    const result = await saveReportEmails(previous, form);
    if (result?.ok) show(false);
    return result;
  }, "Saved");
  return (
    <Dialog open={open} onOpenChange={show}>
      <DialogTrigger asChild>
        <Button variant="outline">
          <Mail aria-hidden />
          {emails.every.length > 0 ? "Emails on" : "Email me"}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Sales by email</DialogTitle>
          <DialogDescription>
            At seven in the morning by your shop&apos;s clock, to <span className="text-foreground inline-block max-w-full wrap-anywhere">{emails.address}</span>. Just for you: your team chooses for itself.
          </DialogDescription>
        </DialogHeader>
        <Form action={action} className="grid gap-5">
          <div className="divide-y rounded-2xl border">
            {CHOICES.map(([value, title, note]) => (
              <label key={value} htmlFor={`email-${value}`} className="flex cursor-pointer items-start gap-3 px-4 py-3.5">
                <Checkbox id={`email-${value}`} name="every" value={value} defaultChecked={emails.every.includes(value)} className="mt-0.5" />
                <span>
                  <span className="block font-medium">{title}</span>
                  <span className="text-muted-foreground block text-sm">{note}</span>
                </span>
              </label>
            ))}
          </div>
          <p className="text-muted-foreground text-sm">Days without a sale are skipped.</p>
          <FormError state={state} />
          <Button type="submit" disabled={pending}>
            {pending && <Loader2 className="animate-spin" />}
            Save
          </Button>
        </Form>
      </DialogContent>
    </Dialog>
  );
}
