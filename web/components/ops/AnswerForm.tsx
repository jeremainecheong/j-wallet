"use client";

import { useActionState, useState } from "react";
import { toast } from "sonner";
import { answerQuestion, closeQuestion } from "@/app/(ops)/help-desk/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { MAX_BODY } from "@/lib/help/topics";
import { sendForm, useAction } from "@/lib/reach";

const EMPTY = { key: "", body: "", how: "answer" };

export function AnswerForm({ id }: { id: string }) {
  const [draft, setDraft] = useState(EMPTY);
  const [state, action, pending] = useActionState(async (previous: ActionResult, form: FormData) => {
    const result = await sendForm(answerQuestion, previous, form);
    if (result?.ok) {
      toast.success(form.get("how") === "note" ? "Note kept" : "Sent by email");
      // Unless they are already writing the next one.
      setDraft((now) => (now.key === form.get("key") ? EMPTY : now));
    }
    return result;
  }, null);
  // One key for the same words sent the same way, however often.
  const change = (next: Partial<typeof EMPTY>) => setDraft((now) => ({ ...now, ...next, key: "" }));
  const send = (form: FormData) => {
    const key = draft.key || crypto.randomUUID();
    setDraft((now) => ({ ...now, key }));
    form.set("key", key);
    action(form);
  };
  const note = draft.how === "note";
  return (
    <Form action={send} className="grid gap-3">
      <input type="hidden" name="id" value={id} />
      <fieldset className="flex flex-wrap gap-x-6">
        <legend className="sr-only">Who is this for?</legend>
        {[
          ["answer", "Answer them"],
          ["note", "Note for staff"],
        ].map(([value, label]) => (
          <label key={value} className="flex min-h-11 cursor-pointer items-center gap-2.5 text-sm font-medium">
            <input type="radio" name="how" value={value} checked={draft.how === value} onChange={() => change({ how: value })} className="accent-primary size-4" />
            {label}
          </label>
        ))}
      </fieldset>
      <Label htmlFor="answer-body" className="sr-only">
        {note ? "Note" : "Answer"}
      </Label>
      <Textarea
        id="answer-body"
        name="body"
        rows={5}
        maxLength={MAX_BODY}
        required
        value={draft.body}
        onChange={(event) => change({ body: event.target.value })}
        placeholder={note ? "Only staff see this." : "They read this in their email."}
      />
      <Refused state={state} />
      <Button type="submit" disabled={pending} className="justify-self-start">
        {pending && <Loader2 className="animate-spin" />} {note ? "Keep note" : "Send answer"}
      </Button>
    </Form>
  );
}

export function CloseButton({ id }: { id: string }) {
  const [state, action, pending] = useAction(closeQuestion);
  return (
    <Form action={action} className="grid gap-3 border-t pt-5">
      <input type="hidden" name="id" value={id} />
      <Button type="submit" variant="outline" disabled={pending} className="justify-self-start">
        {pending && <Loader2 className="animate-spin" />} Close question
      </Button>
      <p className="text-muted-foreground text-xs text-pretty">They are not told. It opens again if they write back.</p>
      <Refused state={state} />
    </Form>
  );
}

function Refused({ state }: { state: ActionResult }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
    </Alert>
  );
}
