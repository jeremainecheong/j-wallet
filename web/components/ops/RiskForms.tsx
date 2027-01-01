"use client";

import { useActionState, useState } from "react";
import { toast } from "sonner";
import { addEntry, removeEntry, removeRule, saveRule, type Trial } from "@/app/(ops)/risk/actions";
import { Form } from "@/components/Form";
import { Loader2, Plus } from "@/components/icons";
import { FormError } from "@/components/merchant/formState";
import { useToastAction } from "@/components/team/useToastAction";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import type { ActionResult } from "@/lib/actionResult";
import { formatMoney } from "@/lib/ops/format";
import { OPERATIONS, SIGNALS, SIGNALS_OF } from "@/lib/ops/risk";
import { sendForm } from "@/lib/reach";
import { ui as styles } from "./ui";

const MAX_CONDITIONS = 5;

export function RemoveButton({ id, what, name }: { id: string; what: "rule" | "entry"; name: string }) {
  const [state, action, pending] = useToastAction(what === "rule" ? removeRule : removeEntry, "Removed");
  return (
    <form action={action} className="flex items-center gap-3">
      <input type="hidden" name="id" value={id} />
      {state && !state.ok && (
        <span role="alert" className="text-destructive text-sm">
          {state.error}
        </span>
      )}
      <Button type="submit" size="sm" variant="outline" disabled={pending} aria-label={`Remove ${name}`}>
        Remove
      </Button>
    </form>
  );
}

export function AddEntryDialog() {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm" variant="outline">
          <Plus /> Add somebody
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <EntryForm onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function EntryForm({ onDone }: { onDone: () => void }) {
  const [state, action, pending] = useToastAction(addEntry, () => {
    onDone();
    return "Added to the list";
  });
  const [kind, setKind] = useState("buyer");
  return (
    <Form action={action} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>Add somebody</DialogTitle>
        <DialogDescription>
          It holds until somebody removes it. A trusted customer is still checked when they use a new browser. Cards and browsers are added from a
          review.
        </DialogDescription>
      </DialogHeader>
      <div className="grid grid-cols-2 gap-3 big-text:grid-cols-1">
        <Choice label="Who" name="kind" value={kind} onChange={setKind} options={{ buyer: "Customer", merchant: "Shop" }} />
        <Choice label="From now on" name="treatment" options={{ BLOCK: "Always stop", TRUST: "Always trust" }} />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="entry-value">{kind === "buyer" ? "Their email address or customer number" : "Shop number"}</Label>
        <Input id="entry-value" name="value" className="h-11" autoComplete="off" spellCheck={false} required />
      </div>
      <div className="grid gap-2">
        <Label htmlFor="entry-note">Why</Label>
        <Input id="entry-note" name="note" className="h-11" maxLength={500} autoComplete="off" />
      </div>
      <FormError state={state} />
      <DialogFooter>
        <Button type="submit" disabled={pending}>
          {pending && <Loader2 className="animate-spin" />}
          Add to the list
        </Button>
      </DialogFooter>
    </Form>
  );
}

type ChoiceProps = {
  label: string;
  name: string;
  options: Record<string, string>;
  value?: string;
  onChange?: (value: string) => void;
  hideLabel?: boolean;
};

function Choice({ label, name, options, value, onChange, hideLabel = false }: ChoiceProps) {
  return (
    <label className="grid min-w-0 gap-2 text-sm font-medium">
      <span className={hideLabel ? "sr-only" : undefined}>{label}</span>
      <select name={name} value={value} onChange={onChange && ((event) => onChange(event.target.value))} className={`${styles.select} h-11 w-full min-w-0`}>
        {Object.entries(options).map(([key, text]) => (
          <option key={key} value={key}>
            {text}
          </option>
        ))}
      </select>
    </label>
  );
}

export function NewRuleDialog() {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button size="sm">
          <Plus /> New rule
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-xl">
        <RuleForm onDone={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

type Condition = { id: number; signal: string; value: string };

function RuleForm({ onDone }: { onDone: () => void }) {
  const [operation, setOperation] = useState("transfer");
  const [conditions, setConditions] = useState<Condition[]>([{ id: 0, signal: "amount", value: "" }]);
  // What was tried stops being true as soon as anything in the form changes.
  const [trial, setTrial] = useState<Trial | null>(null);
  const [state, action, pending] = useActionState<ActionResult<{ trial?: Trial }>, FormData>(async (previous, form) => {
    const result = await sendForm(saveRule, previous, form);
    if (result?.ok && result.trial) setTrial(result.trial);
    else if (result?.ok) {
      toast.success("The rule is on");
      onDone();
    }
    return result;
  }, null);
  const names = SIGNALS_OF[operation];
  const change = (id: number, changes: Partial<Condition>) => setConditions((all) => all.map((one) => (one.id === id ? { ...one, ...changes } : one)));

  return (
    <Form action={action} onChange={() => setTrial(null)} className="grid gap-5">
      <DialogHeader>
        <DialogTitle>New rule</DialogTitle>
        <DialogDescription>It comes before the score. When several rules fit, the strictest one counts.</DialogDescription>
      </DialogHeader>
      <div className="grid gap-2">
        <Label htmlFor="rule-name">Name</Label>
        <Input id="rule-name" name="name" className="h-11" maxLength={80} autoComplete="off" placeholder="Large transfers to new accounts" required />
      </div>
      <div className="grid grid-cols-2 gap-3 big-text:grid-cols-1">
        <Choice
          label="For every"
          name="operation"
          value={operation}
          options={OPERATIONS}
          onChange={(next) => {
            setOperation(next);
            setConditions([{ id: 0, signal: "amount", value: "" }]);
          }}
        />
        <Choice label="Do this" name="do" options={{ HOLD: "Keep it waiting", BLOCK: "Stop it", ALLOW: "Let it through" }} />
      </div>
      <fieldset className="grid gap-3">
        <legend className="mb-2 text-sm font-medium">When all of this is true</legend>
        {conditions.map((condition) => (
          <ConditionRow
            key={condition.id}
            condition={condition}
            names={names}
            onChange={(changes) => change(condition.id, changes)}
            onRemove={conditions.length > 1 ? () => setConditions((all) => all.filter((one) => one.id !== condition.id)) : undefined}
          />
        ))}
        {conditions.length < MAX_CONDITIONS && (
          <Button
            type="button"
            size="sm"
            variant="ghost"
            className="justify-self-start"
            onClick={() => {
              setTrial(null);
              setConditions((all) => [...all, { id: Math.max(...all.map((one) => one.id)) + 1, signal: names[1], value: "" }]);
            }}
          >
            <Plus /> And
          </Button>
        )}
      </fieldset>
      {trial && <TrialResult trial={trial} />}
      <FormError state={state} />
      <DialogFooter>
        <Button type="submit" name="step" value="try" variant={trial ? "outline" : "default"} disabled={pending}>
          {pending && !trial && <Loader2 className="animate-spin" />}
          Try it on the last 30 days
        </Button>
        {trial && (
          <Button type="submit" name="step" value="add" disabled={pending}>
            {pending && <Loader2 className="animate-spin" />}
            Switch it on
          </Button>
        )}
      </DialogFooter>
    </Form>
  );
}

function ConditionRow({ condition, names, onChange, onRemove }: { condition: Condition; names: string[]; onChange: (changes: Partial<Condition>) => void; onRemove?: () => void }) {
  const [label, unit] = SIGNALS[condition.signal];
  const yesNo = unit === "yes_no";
  return (
    <div className="grid grid-cols-[minmax(0,1fr)_auto] gap-2 sm:grid-cols-[minmax(0,1fr)_8.5rem_7rem_auto] sm:items-center">
      <Choice
        label="Fact"
        name="signal"
        hideLabel
        value={condition.signal}
        options={Object.fromEntries(names.map((name) => [name, SIGNALS[name][0]]))}
        onChange={(signal) => onChange({ signal, value: SIGNALS[signal][1] === "yes_no" ? "yes" : "" })}
      />
      {yesNo ? (
        <>
          <input type="hidden" name="op" value="is" />
          <Choice label={label} name="value" hideLabel value={condition.value} options={{ yes: "Yes", no: "No" }} onChange={(value) => onChange({ value })} />
        </>
      ) : (
        <>
          <Choice label="Compared" name="op" hideLabel options={{ at_least: "at least", at_most: "at most" }} />
          <Input
            name="value"
            aria-label={label}
            value={condition.value}
            onChange={(event) => onChange({ value: event.target.value })}
            inputMode="decimal"
            placeholder={unit === "money" ? "500.00" : "5"}
            className="h-11"
            autoComplete="off"
            required
          />
        </>
      )}
      {onRemove && (
        <Button type="button" size="sm" variant="ghost" onClick={onRemove} aria-label={`Remove the condition on ${label}`}>
          Remove
        </Button>
      )}
    </div>
  );
}

function TrialResult({ trial }: { trial: Trial }) {
  const count = (number: number) => number.toLocaleString("en-US");
  const fresh = trial.matched - trial.unchanged;
  return (
    <div className="bg-muted/60 grid gap-1 rounded-2xl px-4 py-3 text-sm" aria-live="polite" data-testid="rule-trial">
      <p className="font-medium">
        It fits {count(trial.matched)} of {count(trial.checked)}, worth {formatMoney(trial.matched_amount, trial.currency)}.
      </p>
      {trial.matched > 0 && (
        <p className="text-muted-foreground text-pretty">
          {trial.fraud === 0 ? "None of them turned out to be fraud" : `${count(trial.fraud)} turned out to be fraud`}.{" "}
          {fresh === 0 ? "The checks did the same with all of them already." : `The rule would have changed what happened to ${count(fresh)}.`}
        </p>
      )}
    </div>
  );
}
