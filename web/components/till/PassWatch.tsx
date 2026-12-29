"use client";

import { usePathname, useRouter } from "next/navigation";
import { toast } from "sonner";
import type { PassesToday } from "@/lib/merchant/subscriptions";
import { chime } from "@/lib/till/chime";
import { usePasses } from "@/lib/till/passes";

const EVERY_MS = 3000;

// Somebody uses a pass while the till shows something else: say so there, with the number on their phone.
export function PassWatch({ shop, first }: { shop: string; first: PassesToday }) {
  const pathname = usePathname();
  const router = useRouter();
  const elsewhere = pathname !== "/till/passes";
  usePasses(shop, first, EVERY_MS, (uses) => {
    if (!elsewhere) return;
    chime();
    for (const use of uses.slice(0, 3)) {
      toast.success(`1 ${use.name}, number ${use.number}`, {
        id: use.id,
        description: use.plan_name,
        duration: 12_000,
        action: { label: "See all", onClick: () => router.push("/till/passes") },
      });
    }
  });
  return null;
}
