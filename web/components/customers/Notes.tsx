"use client";

import { useRef } from "react";
import { addNote, removeNote } from "@/app/(merchant)/dashboard/customers/actions";
import { Form } from "@/components/Form";
import { Loader2, Trash } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Time } from "@/components/Time";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { seconds, type CustomerDetail } from "@/lib/merchant/customers";

// What the team wants to remember. Customers never see it, but may ask for it one day, so it says so.
export function Notes({ customer, notes }: { customer: string; notes: CustomerDetail["notes"] }) {
  const field = useRef<HTMLTextAreaElement>(null);
  const [added, add, adding] = useToastAction(addNote, () => {
    if (field.current) field.current.value = "";
    return "Note added";
  });
  return (
    <section aria-label="Notes" className="surface p-6">
      <h2 className="font-display text-xl">Notes</h2>
      <Form action={add} className="mt-4 grid gap-3">
        <input type="hidden" name="customer" value={customer} />
        <Label htmlFor="note" className="sr-only">
          New note
        </Label>
        <Textarea ref={field} id="note" name="body" maxLength={1000} placeholder="Oat milk, always sits by the window" required />
        <FormError state={added} />
        <div className="flex flex-wrap items-center justify-between gap-3">
          <p className="text-muted-foreground max-w-52 text-xs">Only your team reads these. Write nothing you would not show them.</p>
          <Button type="submit" size="sm" disabled={adding}>
            {adding && <Loader2 className="animate-spin" />}
            Add note
          </Button>
        </div>
      </Form>
      {notes.length > 0 && (
        <ul className="mt-5 divide-y border-t">
          {notes.map((note) => (
            <Note key={note.id} customer={customer} note={note} />
          ))}
        </ul>
      )}
    </section>
  );
}

function Note({ customer, note }: { customer: string; note: CustomerDetail["notes"][number] }) {
  const [, remove, removing] = useToastAction(removeNote, "Note deleted");
  return (
    <li className="flex items-start gap-3 py-4 last:pb-0">
      <div className="min-w-0 flex-1">
        <p className="text-sm break-words whitespace-pre-line">{note.body}</p>
        <p className="text-muted-foreground mt-1 text-xs">
          {note.written_by ?? "Someone who left the team"}, <Time at={seconds(note.created_at)} day />
        </p>
      </div>
      <Form action={remove}>
        <input type="hidden" name="customer" value={customer} />
        <input type="hidden" name="id" value={note.id} />
        <Button type="submit" size="icon" variant="ghost" disabled={removing} aria-label={`Delete note: ${note.body.slice(0, 40)}`}>
          {removing ? <Loader2 className="animate-spin" /> : <Trash />}
        </Button>
      </Form>
    </li>
  );
}
