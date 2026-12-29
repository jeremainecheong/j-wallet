"use server";

import { revalidatePath } from "next/cache";
import { type ActionResult, failure, text } from "@/lib/actionResult";
import { helpApi } from "@/lib/help/server";
import type { Conversation } from "@/lib/help/topics";

export type Asked = ActionResult<{ reference: string; email: string }>;

export async function askForHelp(_prev: Asked, form: FormData): Promise<Asked> {
  const fields = Object.fromEntries(["key", "email", "name", "topic", "body"].map((name) => [name, text(form, name)]));
  try {
    const { reference } = await helpApi<{ reference: string }>("/help/requests", fields);
    return { ok: true, reference, email: fields.email };
  } catch (error) {
    return failure(error);
  }
}

export async function replyToHelp(_prev: ActionResult, form: FormData): Promise<ActionResult> {
  const secret = text(form, "secret");
  try {
    await helpApi<Conversation>("/help/link/replies", { secret, key: text(form, "key"), body: text(form, "body") });
  } catch (error) {
    return failure(error);
  }
  revalidatePath("/help/requests/[secret]", "page");
  return { ok: true };
}
