"use client";

import { useActionState, useEffect, useState } from "react";
import { toast } from "sonner";
import { openIncident, updateIncident } from "@/app/(ops)/incidents/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2 } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import { PARTS, STAGES } from "@/lib/status";

const CHOICE = "hover:bg-accent/60 has-checked:bg-accent flex min-h-11 cursor-pointer items-center gap-3 rounded-xl px-3 text-sm";
const KINDS = [
  { value: "INCIDENT", label: "Something is wrong" },
  { value: "MAINTENANCE", label: "We plan some work" },
] as const;
const LEVELS = [
  { value: "DEGRADED", label: "It is slow or late" },
  { value: "OUTAGE", label: "It is not working" },
] as const;

export function AnnounceButton() {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="gold">Announce something</Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Announce something</DialogTitle>
          <DialogDescription>Everyone can read this. Say what people notice and what they can do, not what broke inside.</DialogDescription>
        </DialogHeader>
        <AnnounceForm done={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

// Mounted with the dialog, so every opening is a new announcement with its own key.
function AnnounceForm({ done }: { done: () => void }) {
  const [key] = useState(() => crypto.randomUUID());
  const [kind, setKind] = useState<(typeof KINDS)[number]["value"]>("INCIDENT");
  const [state, action, pending] = useActionState(openIncident, null);
  useEffect(() => {
    if (!state?.ok) return;
    toast.success("It is on the status page.");
    done();
  }, [state, done]);

  // The fields hold this person's local time; what leaves is the moment itself.
  const send = (form: FormData) => {
    for (const name of ["starts_at", "ends_at"]) form.set(name, String(Math.floor(new Date(String(form.get(name) ?? "")).getTime() / 1000) || 0));
    action(form);
  };

  return (
    <Form action={send} className="grid gap-5">
      <input type="hidden" name="key" value={key} />
      <Choice legend="What is it?" name="kind" options={KINDS} value={kind} onChange={(value) => setKind(value as typeof kind)} />
      {kind === "INCIDENT" ? (
        <Choice legend="How bad is it?" name="level" options={LEVELS} />
      ) : (
        <>
          <input type="hidden" name="level" value="OPERATIONAL" />
          <div className="grid gap-4 sm:grid-cols-2">
            <Field id="incident-starts" label="Starts">
              <Input id="incident-starts" name="starts_at" type="datetime-local" required />
            </Field>
            <Field id="incident-ends" label="Ends">
              <Input id="incident-ends" name="ends_at" type="datetime-local" required />
            </Field>
          </div>
        </>
      )}
      <fieldset>
        <legend className="mb-2 text-sm font-medium">What does it touch?</legend>
        <div className="grid sm:grid-cols-2">
          {Object.entries(PARTS).map(([value, part]) => (
            <label key={value} className={CHOICE}>
              <input type="checkbox" name="components" value={value} className="accent-primary size-4 shrink-0" />
              {part.name}
            </label>
          ))}
        </div>
      </fieldset>
      <Field id="incident-title" label="Title">
        <Input id="incident-title" name="title" required maxLength={120} placeholder={kind === "INCIDENT" ? "Receipts are arriving late" : "Work on payouts"} />
      </Field>
      <Field id="incident-body" label="Message">
        <Textarea id="incident-body" name="body" required maxLength={2000} rows={4} />
      </Field>
      <Refused state={state} />
      <DialogFooter>
        <DialogClose asChild>
          <Button type="button" variant="ghost">
            Cancel
          </Button>
        </DialogClose>
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />} Publish
        </Button>
      </DialogFooter>
    </Form>
  );
}

const NEXT = { INCIDENT: ["INVESTIGATING", "IDENTIFIED", "MONITORING", "RESOLVED"], MAINTENANCE: ["SCHEDULED", "COMPLETED"] } as const;

export function UpdateForm({ incident }: { incident: { id: string; kind: keyof typeof NEXT; stage: string } }) {
  const [round, setRound] = useState(0);
  const [open, setOpen] = useState(false);
  if (!open) {
    return (
      <Button variant="outline" className="mt-6" onClick={() => setOpen(true)}>
        Write an update
      </Button>
    );
  }
  const done = () => {
    setRound(round + 1);
    setOpen(false);
  };
  return <Update key={round} incident={incident} done={done} cancel={() => setOpen(false)} />;
}

function Update({ incident, done, cancel }: { incident: { id: string; kind: keyof typeof NEXT; stage: string }; done: () => void; cancel: () => void }) {
  const [key] = useState(() => crypto.randomUUID());
  const [state, action, pending] = useActionState(updateIncident, null);
  useEffect(() => {
    if (!state?.ok) return;
    toast.success("Your update is on the status page.");
    done();
  }, [state, done]);
  const id = `update-${incident.id}`;
  return (
    <Form action={action} className="mt-6 grid gap-5 border-t pt-6">
      <input type="hidden" name="key" value={key} />
      <input type="hidden" name="incident" value={incident.id} />
      <Choice legend="Where does it stand?" name="stage" options={NEXT[incident.kind].map((value) => ({ value, label: STAGES[value] }))} initial={incident.stage} />
      <Field id={id} label="Message">
        <Textarea id={id} name="body" required maxLength={2000} rows={3} autoFocus />
      </Field>
      <Refused state={state} />
      <div className="flex flex-wrap gap-2">
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />} Publish
        </Button>
        <Button type="button" variant="ghost" onClick={cancel}>
          Cancel
        </Button>
      </div>
    </Form>
  );
}

type Options = readonly { value: string; label: string }[];

function Choice({ legend, name, options, value, onChange, initial }: { legend: string; name: string; options: Options; value?: string; onChange?: (value: string) => void; initial?: string }) {
  return (
    <fieldset>
      <legend className="mb-2 text-sm font-medium">{legend}</legend>
      <div className="grid sm:grid-cols-2">
        {options.map((option) => (
          <label key={option.value} className={CHOICE}>
            <input
              type="radio"
              name={name}
              value={option.value}
              required
              className="accent-primary size-4 shrink-0"
              {...(onChange ? { checked: value === option.value, onChange: () => onChange(option.value) } : { defaultChecked: initial === option.value })}
            />
            {option.label}
          </label>
        ))}
      </div>
    </fieldset>
  );
}

function Field({ id, label, children }: { id: string; label: string; children: React.ReactNode }) {
  return (
    <div className="grid gap-2">
      <Label htmlFor={id}>{label}</Label>
      {children}
    </div>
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
