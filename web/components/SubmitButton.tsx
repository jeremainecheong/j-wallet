"use client";

import { useFormStatus } from "react-dom";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";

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
