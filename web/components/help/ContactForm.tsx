"use client";

import { useActionState, useEffect, useRef, useState } from "react";
import { askForHelp } from "@/app/help/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { MAX_BODY, TOPICS } from "@/lib/help/topics";

export function ContactForm({ topic }: { topic: string }) {
  const [key, setKey] = useState("");
  const [state, action, pending] = useActionState(askForHelp, null);
  const done = useRef<HTMLHeadingElement>(null);
  // One key for one question, however often it is sent.
  const send = (form: FormData) => {
    const id = key || crypto.randomUUID();
    setKey(id);
    form.set("key", id);
    action(form);
  };
  useEffect(() => {
    if (state?.ok) done.current?.focus();
  }, [state]);

  if (state?.ok) {
    return (
      <div className="bg-vault rise-in self-start rounded-[1.75rem] p-7 md:p-9">
        <h2 ref={done} tabIndex={-1} className="font-display text-2xl outline-none md:text-3xl">
          We got it
        </h2>
        <p className="mt-3 text-pretty">
          We sent a note to <strong className="font-semibold break-all">{state.email}</strong>. The answer comes to the same address, and you can add to your question from the link in it.
        </p>
        <dl className="mt-6 border-t pt-5">
          <dt className="text-muted-foreground text-sm">Your reference</dt>
          <dd className="tabular mt-1 text-2xl font-semibold tracking-tight">{state.reference}</dd>
        </dl>
        <p className="text-muted-foreground mt-6 text-sm text-pretty">No email after a few minutes? The address may have a typing mistake in it, or it is in your spam folder.</p>
      </div>
    );
  }

  return (
    <Form action={send} className="grid gap-6">
      <Field id="help-email" label="Your email address" hint="We answer here.">
        <Input id="help-email" name="email" type="email" autoComplete="email" inputMode="email" maxLength={254} className="h-13 text-base" required aria-describedby="help-email-hint" />
      </Field>
      <Field id="help-name" label="Your name (optional)">
        <Input id="help-name" name="name" autoComplete="name" maxLength={100} className="h-13 text-base" />
      </Field>
      <Field id="help-topic" label="What is it about?">
        <select
          id="help-topic"
          name="topic"
          defaultValue={topic}
          required
          className="border-input dark:bg-input/30 focus-visible:border-ring focus-visible:ring-ring/50 select-chevron h-13 w-full appearance-none rounded-[0.875rem] border bg-card py-1 pr-9 pl-3.5 text-base outline-none focus-visible:ring-[3px]"
        >
          <option value="" disabled>
            Choose one
          </option>
          {TOPICS.map((one) => (
            <option key={one.value} value={one.value}>
              {one.label}
            </option>
          ))}
        </select>
      </Field>
      <Field id="help-body" label="What happened?" hint="Dates, amounts and the shop's name help. Leave out card numbers and sign-in codes: we never need them.">
        <Textarea id="help-body" name="body" className="min-h-44 text-base" maxLength={MAX_BODY} required aria-describedby="help-body-hint" />
      </Field>
      {state && !state.ok && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
        </Alert>
      )}
      <Button type="submit" size="xl" className="justify-self-start px-10 max-sm:w-full" disabled={pending}>
        {pending && <Loader2 className="animate-spin" />} Send
      </Button>
    </Form>
  );
}

function Field({ id, label, hint, children }: { id: string; label: string; hint?: string; children: React.ReactNode }) {
  return (
    <div className="grid gap-2">
      <Label htmlFor={id}>{label}</Label>
      {children}
      {hint && (
        <p id={`${id}-hint`} className="text-muted-foreground text-xs text-pretty">
          {hint}
        </p>
      )}
    </div>
  );
}
