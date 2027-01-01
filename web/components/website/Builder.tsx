"use client";

import { useId, useState } from "react";
import { CopyButton } from "@/components/docs/CopyButton";
import { ExternalLink } from "@/components/icons";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { LAYOUTS, LOOKS, PLAIN, SHAPES, snippet, type ButtonStyle } from "@/lib/embed/snippet";
import { cn } from "@/lib/utils";
import { BuyButton } from "./BuyButton";

export type ForSale = { id: string; code: string; title: string; price: string; label: string };

// Choose what to sell and how the button looks, press the real thing, copy the lines.
export function Builder({ links, origin, start }: { links: ForSale[]; origin: string; start: string }) {
  const [chosen, setChosen] = useState(start);
  const [style, setStyle] = useState<ButtonStyle>(PLAIN);
  const [night, setNight] = useState(false);
  const [paid, setPaid] = useState<string | null>(null);
  const id = useId();
  const link = links.find((one) => one.id === chosen) ?? links[0];
  const label = style.label || link.label;
  const code = snippet(origin, link.code, { ...style, label });
  const change = (next: Partial<ButtonStyle>) => setStyle((now) => ({ ...now, ...next }));

  return (
    <div className="grid grid-cols-1 gap-x-14 gap-y-10 border-t pt-8 lg:grid-cols-[minmax(0,21rem)_minmax(0,1fr)]">
      <div className="grid grid-cols-1 content-start gap-6">
        <div className="grid gap-2">
          <Label htmlFor={`${id}-link`}>What it sells</Label>
          <Select value={link.id} onValueChange={setChosen}>
            <SelectTrigger id={`${id}-link`} className="big-text:data-[size=default]:h-auto big-text:text-left big-text:whitespace-normal big-text:*:data-[slot=select-value]:whitespace-normal w-full">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {links.map((one) => (
                <SelectItem key={one.id} value={one.id}>
                  {one.title}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
          <p className="text-muted-foreground text-xs">{link.price}</p>
        </div>
        <div className="grid gap-2">
          <Label htmlFor={`${id}-label`}>Words on the button</Label>
          <Input id={`${id}-label`} value={style.label} placeholder={link.label} maxLength={60} autoComplete="off" onChange={(event) => change({ label: event.target.value })} />
        </div>
        <Choice legend="Look" options={LOOKS} value={style.look} onChange={(look) => change({ look })} />
        <Choice legend="Corners" options={SHAPES} value={style.shape} onChange={(shape) => change({ shape })} />
        <Choice legend="Show" options={LAYOUTS} value={style.layout} onChange={(layout) => change({ layout })} />
        <div className="grid gap-2">
          <Label htmlFor={`${id}-success`}>Page after paying (optional)</Label>
          <Input
            id={`${id}-success`}
            type="url"
            inputMode="url"
            value={style.successUrl}
            placeholder="https://your.shop/thanks"
            autoComplete="off"
            onChange={(event) => change({ successUrl: event.target.value.trim() })}
          />
          <p className="text-muted-foreground text-xs">Leave it empty and people stay where they were.</p>
        </div>
      </div>

      <div className="grid min-w-0 grid-rows-[1fr_auto] gap-4">
        <section
          aria-label="Preview"
          className={cn("relative grid min-h-64 grid-cols-1 place-items-center gap-4 rounded-[1.75rem] p-6 pt-16 transition-colors big-text:p-4", night ? "bg-[#161a17] text-[#fff]" : "bg-[#e6ece3] text-[#161a17]")}
        >
          <div className="absolute inset-x-5 top-4 flex items-center justify-between gap-3 big-text:static big-text:flex-col">
            <h2 className="text-sm font-medium">Press it, it works</h2>
            <button
              type="button"
              aria-pressed={night}
              onClick={() => setNight((is) => !is)}
              className="rounded-full border border-current/25 px-3 py-1.5 text-xs font-medium outline-none focus-visible:ring-[3px] focus-visible:ring-current/40"
            >
              On a dark page
            </button>
          </div>
          <div className="grid w-full max-w-sm justify-items-center" ref={(element) => listen(element, setPaid)}>
            {/* The page after paying is left out: trying the button here should not leave this page. */}
            <BuyButton code={link.code} style={{ ...style, label, successUrl: "" }} />
          </div>
          <p role="status" className="min-h-5 text-center text-sm">
            {paid && (
              <a href={`/dashboard/orders/${paid}`} className="inline-flex items-center gap-1.5 underline underline-offset-4">
                Test payment made. See the order <ExternalLink className="size-3.5" />
              </a>
            )}
          </p>
        </section>
        <figure className="dark bg-navy min-w-0 overflow-hidden rounded-[1.25rem]">
          <div className="flex min-h-12 items-center justify-between gap-2 pr-2 pl-5 big-text:py-2">
            <figcaption className="text-xs font-medium text-white/70">Paste this where the button should be</figcaption>
            <CopyButton text={code} />
          </div>
          <pre tabIndex={0} className="overflow-x-auto px-5 pt-1 pb-5 font-mono text-[0.8125rem] leading-relaxed text-white/90 outline-none focus-visible:ring-2 focus-visible:ring-white/40 focus-visible:ring-inset">
            <code data-testid="snippet">{code}</code>
          </pre>
        </figure>
      </div>
    </div>
  );
}

// The button says so when it has been paid, the way it does on any page.
function listen(element: HTMLElement | null, paid: (order: string) => void) {
  const hear = (event: Event) => paid((event as CustomEvent<{ order: string }>).detail.order);
  element?.addEventListener("jwallet:paid", hear);
  return () => element?.removeEventListener("jwallet:paid", hear);
}

function Choice<T extends string>({ legend, options, value, onChange }: { legend: string; options: readonly { value: T; label: string }[]; value: T; onChange: (value: T) => void }) {
  const name = useId();
  return (
    <fieldset>
      <legend className="mb-2 text-sm font-medium">{legend}</legend>
      <div className="flex flex-wrap gap-2">
        {options.map((option) => (
          <label
            key={option.value}
            className={cn(
              "pressable has-focus-visible:ring-ring/50 cursor-pointer rounded-[10px] border px-3.5 py-2 text-sm font-medium has-focus-visible:ring-[3px]",
              option.value === value ? "border-primary bg-accent" : "text-muted-foreground hover:bg-accent/60",
            )}
          >
            <input type="radio" name={name} checked={option.value === value} onChange={() => onChange(option.value)} className="sr-only" />
            {option.label}
          </label>
        ))}
      </div>
    </fieldset>
  );
}
