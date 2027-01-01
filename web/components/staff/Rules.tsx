"use client";

import { useOptimistic, useTransition } from "react";
import { toast } from "sonner";
import { setRules } from "@/app/(merchant)/dashboard/staff/actions";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Switch } from "@/components/ui/switch";
import type { StaffRules } from "@/lib/merchant/staff";
import { reach } from "@/lib/reach";

// Whether staff clock in, and who gets the tips.
export function Rules({ rules, manage }: { rules: StaffRules; manage: boolean }) {
  const [shown, show] = useOptimistic(rules);
  const [saving, start] = useTransition();
  const save = (next: StaffRules, done: string) =>
    start(async () => {
      show(next);
      const answer = await reach(() => setRules(next.clock, next.share_tips));
      if (answer?.ok) toast.success(done);
      else toast.error(answer?.error ?? "Something went wrong.");
    });
  return (
    <section aria-label="Hours and tips" className="max-w-3xl divide-y border-y">
      <div className="flex items-center justify-between gap-6 py-6">
        <div>
          <h2 id="clock-title" className="text-[1.15rem] font-semibold tracking-tight">
            Clock in and out
          </h2>
          <p id="clock-text" className="text-muted-foreground mt-1 max-w-xl text-sm text-pretty">
            The till asks people to start work after their PIN, and keeps their hours.
          </p>
        </div>
        <Switch
          checked={shown.clock}
          disabled={saving || !manage}
          aria-labelledby="clock-title"
          aria-describedby="clock-text"
          // Tips are shared by who is at work, so without hours everyone keeps their own.
          onCheckedChange={(clock) => save({ clock, share_tips: clock && shown.share_tips }, clock ? "The till now keeps hours" : "The till no longer keeps hours")}
        />
      </div>
      <div className="py-6">
        <h2 id="tips-rule" className="text-[1.15rem] font-semibold tracking-tight">
          Who gets the tips
        </h2>
        <RadioGroup
          className="mt-4 gap-4"
          aria-labelledby="tips-rule"
          value={shown.share_tips ? "shared" : "own"}
          disabled={saving || !manage}
          onValueChange={(value) => save({ ...shown, share_tips: value === "shared" }, value === "shared" ? "New tips are shared" : "Everyone keeps their own tips")}
        >
          <Choice value="own" title="Whoever sold" text="Everyone keeps the tips on their own sales." />
          <Choice
            value="shared"
            disabled={!shown.clock}
            title="Everyone at work"
            text={shown.clock ? "Each tip is shared equally by everyone clocked in at that location when it was paid." : "Turn on clocking in first, so it is known who was at work."}
          />
        </RadioGroup>
        <p className="text-muted-foreground mt-4 text-sm text-pretty">A change counts for sales from now on. Tips arrive with your payouts, and you pay them to your staff.</p>
      </div>
    </section>
  );
}

function Choice({ value, title, text, disabled }: { value: string; title: string; text: string; disabled?: boolean }) {
  return (
    <Label className="flex items-start gap-3 font-normal">
      <RadioGroupItem value={value} disabled={disabled} className="mt-0.5 size-5" />
      <span>
        <span className="block font-medium">{title}</span>
        <span className="text-muted-foreground mt-0.5 block text-sm leading-snug text-pretty">{text}</span>
      </span>
    </Label>
  );
}
