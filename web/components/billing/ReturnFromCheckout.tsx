"use client";

import { useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { toast } from "sonner";
import { syncBilling } from "@/app/(merchant)/dashboard/billing/actions";

// Lands here after paying. The payment page is faster than its confirmation,
// so ask for the new plan instead of waiting for it.
export function ReturnFromCheckout() {
  const router = useRouter();
  const asked = useRef(false);
  useEffect(() => {
    if (asked.current) return; // effects run twice in development
    asked.current = true;
    const pending = toast.loading("Setting up your plan");
    syncBilling().then((done) => {
      if (done) toast.success(`You are on ${done.plan}`, { id: pending });
      else toast.info("Your payment went through. The new plan shows here in a moment.", { id: pending });
      router.replace("/dashboard/billing", { scroll: false });
    });
  }, [router]);
  return null;
}
