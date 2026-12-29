"use client";

import { useRef } from "react";
import { Plus, Trash } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Switch } from "@/components/ui/switch";
import { blankChoice, MAX_CHOICES, MAX_OPTIONS, suggestions, type DraftChoice, type DraftOption } from "@/lib/products/form";
import type { Option } from "@/lib/products/types";

type Props = { value: DraftOption[]; onChange: (value: DraftOption[]) => void; currency: string; others: Option[][] };

// Size, milk, extras. What the shop already set up on another item is one tap away.
export function OptionsEditor({ value, onChange, currency, others }: Props) {
  const box = useRef<HTMLFieldSetElement>(null);
  const offered = value.length < MAX_OPTIONS ? suggestions(others, currency, value).slice(0, 6) : [];
  const change = (key: string, next: Partial<DraftOption>) => onChange(value.map((option) => (option.key === key ? { ...option, ...next } : option)));
  const add = (option: DraftOption) => {
    onChange([...value, option]);
    // On to the first field of what was just added.
    requestAnimationFrame(() => box.current?.querySelector<HTMLInputElement>(`[data-option="${option.key}"] input`)?.focus());
  };
  return (
    <fieldset ref={box} className="grid min-w-0 gap-3">
      <legend className="mb-2 text-sm font-medium">Options (optional)</legend>
      {value.map((option, i) => (
        <div key={option.key} data-option={option.key} className="grid gap-3 rounded-2xl border p-4">
          <div className="flex items-center gap-2">
            <Input value={option.name} onChange={(event) => change(option.key, { name: event.target.value })} aria-label={`Option ${i + 1}, name`} maxLength={40} placeholder="Size" autoComplete="off" className="h-10 font-medium" />
            <Button type="button" variant="ghost" size="icon" className="size-10 shrink-0" aria-label={`Remove ${option.name || "this option"}`} onClick={() => onChange(value.filter(({ key }) => key !== option.key))}>
              <Trash />
            </Button>
          </div>
          <Choices option={option} onChange={(choices) => change(option.key, { choices })} />
          <label className="flex items-center justify-between gap-4 text-sm">
            Customers may pick several, or none
            <Switch checked={option.kind === "any"} onCheckedChange={(any) => change(option.key, { kind: any ? "any" : "one" })} />
          </label>
        </div>
      ))}
      {offered.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {offered.map((option) => (
            <Button key={option.name} type="button" variant="outline" size="sm" onClick={() => add(option)}>
              <Plus /> {option.name}
            </Button>
          ))}
          <Button type="button" variant="ghost" size="sm" onClick={() => add({ key: blankChoice().key, name: "", kind: "one", choices: [blankChoice(), blankChoice()] })}>
            Something else
          </Button>
        </div>
      )}
    </fieldset>
  );
}

function Choices({ option, onChange }: { option: DraftOption; onChange: (choices: DraftChoice[]) => void }) {
  const { choices } = option;
  const change = (key: string, next: Partial<DraftChoice>) => onChange(choices.map((choice) => (choice.key === key ? { ...choice, ...next } : choice)));
  const label = (choice: DraftChoice, i: number) => choice.name || `choice ${i + 1}`;
  return (
    <ul className="grid gap-2">
      {choices.map((choice, i) => (
        <li key={choice.key} className="big-text:flex-wrap flex items-center gap-2 max-[374px]:flex-wrap">
          <Input value={choice.name} onChange={(event) => change(choice.key, { name: event.target.value })} aria-label={`${option.name || "Option"}, choice ${i + 1}`} maxLength={40} placeholder={i === 0 ? "Small" : "Large"} autoComplete="off" className="h-10 min-w-0 flex-1 max-[374px]:basis-full" />
          <Input value={choice.price} onChange={(event) => change(choice.key, { price: event.target.value })} aria-label={`What ${label(choice, i)} adds to the price`} inputMode="decimal" placeholder="+0.00" autoComplete="off" className="tabular h-10 w-20 shrink-0" />
          <Button
            type="button"
            variant={choice.sold_out ? "default" : "outline"}
            size="sm"
            className="h-10 shrink-0 px-3"
            aria-pressed={choice.sold_out}
            aria-label={`${label(choice, i)} is sold out`}
            onClick={() => change(choice.key, { sold_out: !choice.sold_out })}
          >
            Out
          </Button>
          <Button type="button" variant="ghost" size="icon" className="size-10 shrink-0" aria-label={`Remove ${label(choice, i)}`} disabled={choices.length === 1} onClick={() => onChange(choices.filter(({ key }) => key !== choice.key))}>
            <Trash />
          </Button>
        </li>
      ))}
      {choices.length < MAX_CHOICES && (
        <li>
          <Button type="button" variant="ghost" size="sm" onClick={() => onChange([...choices, blankChoice()])}>
            <Plus /> Add a choice
          </Button>
        </li>
      )}
    </ul>
  );
}
