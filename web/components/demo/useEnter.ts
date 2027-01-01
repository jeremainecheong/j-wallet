"use client";

import { useRouter } from "next/navigation";
import { startTransition, useState } from "react";
import { toast } from "sonner";
import { enterBuyer, enterMerchant, enterOperator, type Entered } from "@/app/demo/actions";
import { VERIFY_SIGN_IN_MUTATION, type VerifySignInData, type VerifySignInVariables } from "@/graphql/auth";
import { markSignedIn, rememberEmail } from "@/lib/buyerSession";
import { PERSONAS, type DemoRole } from "@/lib/demo/config";
import { graphql } from "@/lib/graphql";

const doors: Record<DemoRole, () => Promise<Entered>> = { buyer: enterBuyer, merchant: enterMerchant, operator: enterOperator };

const TRIES = 5;

async function walkIn(role: DemoRole): Promise<boolean> {
  const entered = await doors[role]();
  if (!entered.ok || !entered.signIn) return entered.ok;
  const { signInId, code, email } = entered.signIn;
  const { verifySignIn } = await graphql<VerifySignInData, VerifySignInVariables>(VERIFY_SIGN_IN_MUTATION, { input: { signInId, code } });
  if (!verifySignIn.token) return false;
  markSignedIn();
  rememberEmail(email);
  return true;
}

// Walks in as one of the cast and opens their first page, or another of theirs. Says whether the door opened.
export function useEnter() {
  const router = useRouter();
  const [entering, setEntering] = useState<DemoRole | null>(null);

  async function enter(role: DemoRole, to = PERSONAS[role].home): Promise<boolean> {
    if (entering) return false;
    setEntering(role);
    try {
      // A code stops working when somebody else comes in as the same person a moment before, so take another.
      for (let tries = 1; !(await walkIn(role)); tries++) {
        if (tries === TRIES) throw new Error("the door is shut");
        await new Promise((resolve) => window.setTimeout(resolve, Math.random() * 400 * tries));
      }
      // On the way until the page behind the door is there.
      startTransition(() => {
        router.push(to);
        router.refresh();
        setEntering(null);
      });
      return true;
    } catch {
      toast.error("That door is stuck. Give it a moment and try again.");
      setEntering(null);
      return false;
    }
  }

  return { enter, entering };
}
