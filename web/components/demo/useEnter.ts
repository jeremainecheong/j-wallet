"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import { toast } from "sonner";
import { enterBuyer, enterMerchant, enterOperator, type Entered } from "@/app/demo/actions";
import { VERIFY_SIGN_IN_MUTATION, type VerifySignInData, type VerifySignInVariables } from "@/graphql/auth";
import { markSignedIn, rememberEmail } from "@/lib/buyerSession";
import { PERSONAS, type DemoRole } from "@/lib/demo/config";
import { graphql } from "@/lib/graphql";

const doors: Record<DemoRole, () => Promise<Entered>> = { buyer: enterBuyer, merchant: enterMerchant, operator: enterOperator };

// Walks in as one of the cast and opens their first page.
export function useEnter() {
  const router = useRouter();
  const [entering, setEntering] = useState<DemoRole | null>(null);

  async function enter(role: DemoRole) {
    if (entering) return;
    setEntering(role);
    try {
      const entered = await doors[role]();
      if (!entered.ok) throw new Error("the door is shut");
      if (entered.signIn) {
        const { signInId, code, email } = entered.signIn;
        const { verifySignIn } = await graphql<VerifySignInData, VerifySignInVariables>(VERIFY_SIGN_IN_MUTATION, {
          input: { signInId, code },
        });
        if (!verifySignIn.token) throw new Error("no session");
        markSignedIn();
        rememberEmail(email);
      }
      router.push(PERSONAS[role].home);
      router.refresh();
    } catch {
      toast.error("That door is stuck. Give it a moment and try again.");
    } finally {
      setEntering(null);
    }
  }

  return { enter, entering };
}
