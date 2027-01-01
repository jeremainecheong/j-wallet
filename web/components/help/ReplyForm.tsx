"use client";

import { useActionState, useState } from "react";
import { replyToHelp } from "@/app/help/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { MAX_BODY } from "@/lib/help/topics";
import { sendForm } from "@/lib/reach";

export function ReplyForm({ secret }: { secret: string }) {
  const [draft, setDraft] = useState({ key: "", body: "" });
  const [state, action, pending] = useActionState(async (previous: ActionResult, form: FormData) => {
    const result = await sendForm(replyToHelp, previous, form);
    // Unless they are already writing the next one.
    if (result?.ok) setDraft((now) => (now.key === form.get("key") ? { key: "", body: "" } : now));
    return result;
  }, null);
  const send = (form: FormData) => {
    const key = draft.key || crypto.randomUUID();
    setDraft((now) => ({ ...now, key }));
    form.set("key", key);
    action(form);
  };
  return (
    <Form action={send} className="mt-10 grid gap-3 border-t pt-8">
      <input type="hidden" name="secret" value={secret} />
      <Label htmlFor="help-reply">Add to this</Label>
      <Textarea
        id="help-reply"
        name="body"
        rows={4}
        maxLength={MAX_BODY}
        required
        value={draft.body}
        // Other words are another message.
        onChange={(event) => setDraft({ key: "", body: event.target.value })}
      />
      {state && !state.ok && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
        </Alert>
      )}
      <div className="flex items-center gap-4">
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />} Send
        </Button>
        <p role="status" className="text-muted-foreground text-sm">
          {state?.ok && !pending && !draft.body && "Sent. We will answer by email."}
        </p>
      </div>
    </Form>
  );
}
