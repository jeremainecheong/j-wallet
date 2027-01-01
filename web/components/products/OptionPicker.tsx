"use client";

import { Check } from "@/components/icons";
import { choose } from "@/lib/products/choices";
import type { Option } from "@/lib/products/types";
import { cn } from "@/lib/utils";

// Size, milk, extras: one row of pills for each, big enough for a thumb.
export function OptionPicker({ options, chosen, onChange, money }: { options: Option[]; chosen: string[]; onChange: (chosen: string[]) => void; money: (minor: number) => string }) {
  return (
    <div className="space-y-5">
      {options.map((option) => (
        <fieldset key={option.id} className="min-w-0">
          <legend className="mb-2.5 font-semibold">{option.name}</legend>
          <div className="flex flex-wrap gap-2">
            {option.choices.map((choice) => {
              const on = chosen.includes(choice.id);
              return (
                <label
                  key={choice.id}
                  className={cn(
                    "has-focus-visible:ring-ring/60 flex min-h-11 cursor-pointer touch-manipulation items-center gap-2 rounded-[0.875rem] border px-4 py-2 font-medium transition-colors select-none has-focus-visible:ring-[3px]",
                    on ? "border-primary bg-vault shadow-[inset_0_0_0_1px_var(--primary)]" : "border-input hover:bg-muted",
                    choice.sold_out && "text-muted-foreground cursor-not-allowed line-through",
                  )}
                >
                  <input
                    type={option.kind === "one" ? "radio" : "checkbox"}
                    name={option.id}
                    checked={on}
                    disabled={choice.sold_out}
                    onChange={() => onChange(choose(option, chosen, choice.id))}
                    className="sr-only"
                  />
                  {option.kind === "any" && on && <Check className="size-4" aria-hidden />}
                  {choice.name}
                  {choice.price > 0 && <span className={"tabular text-muted-foreground font-normal"}>+{money(choice.price)}</span>}
                  {choice.sold_out && <span className="sr-only">, sold out</span>}
                </label>
              );
            })}
          </div>
        </fieldset>
      ))}
    </div>
  );
}
