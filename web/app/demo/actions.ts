"use server";

import { demoPost } from "@/lib/demo/server";
import { setOpsSession } from "@/lib/ops/session";
import { setOpenMerchant, setSession } from "@/lib/team/session";

export type Entered = { ok: true; signIn?: { signInId: string; code: string; email: string } } | { ok: false };

// Walks in as one of the cast. Next.js runs actions for POSTs from our own pages only, so no other site can sign a
// visitor in. Each session is a real one, opened the way its owner would open it.
export async function enterBuyer(): Promise<Entered> {
  return entering(async () => {
    const door = await demoPost<{ sign_in_id: string; code: string; email: string }>("/enter/buyer");
    // The browser keeps the buyer's session, so it trades the code for one itself.
    return { ok: true, signIn: { signInId: door.sign_in_id, code: door.code, email: door.email } };
  });
}

export async function enterMerchant(): Promise<Entered> {
  return entering(async () => {
    const door = await demoPost<{ session_token: string; session_expires_at: number; merchant_id: string }>("/enter/merchant");
    await setSession(door.session_token, door.session_expires_at);
    await setOpenMerchant(door.merchant_id);
    return { ok: true };
  });
}

export async function enterOperator(): Promise<Entered> {
  return entering(async () => {
    const door = await demoPost<{ session_token: string; session_expires_at: number }>("/enter/operator");
    await setOpsSession(door.session_token, door.session_expires_at);
    return { ok: true };
  });
}

export async function startOver(): Promise<{ ok: boolean }> {
  try {
    await demoPost("/reset");
    return { ok: true };
  } catch (error) {
    console.error(error);
    return { ok: false };
  }
}

async function entering(open: () => Promise<Entered>): Promise<Entered> {
  try {
    return await open();
  } catch (error) {
    console.error(error);
    return { ok: false };
  }
}
