"use client";

import { useFormStatus } from "react-dom";
import { toast } from "sonner";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { reach } from "@/lib/reach";

// Sends the form it is in, and turns until the answer is there. For a form whose action says nothing itself, like signing out:
// without it a press looks as if nothing had happened while the server is slow.
export function SubmitButton({ icon, children, ...props }: Omit<React.ComponentProps<typeof Button>, "type" | "disabled" | "asChild"> & { icon?: React.ReactNode }) {
  const { pending } = useFormStatus();
  return (
    <Button type="submit" disabled={pending} aria-busy={pending || undefined} {...props}>
      {pending ? <Loader2 className="animate-spin" /> : icon}
      {children}
    </Button>
  );
}

/** A form whose action leads away from here, like signing out. When the server cannot be reached it says so, and you stay. */
export function LeaveForm({ action, ...props }: Omit<React.ComponentProps<"form">, "action"> & { action: () => Promise<void> }) {
  const leave = async () => {
    const unheard = await reach(action);
    if (unheard) toast.error(unheard.error);
  };
  return <form action={leave} {...props} />;
}
