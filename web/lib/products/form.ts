// What the product form edits: prices as typed, and ids only for what exists.
import { parseMoney } from "@/lib/money";
import { minorToDecimal } from "@/lib/ops/format";
import type { Option } from "./types";

export type DraftChoice = { key: string; id?: string; name: string; price: string; sold_out: boolean };
export type DraftOption = { key: string; id?: string; name: string; kind: Option["kind"]; choices: DraftChoice[] };

export const MAX_OPTIONS = 6;
export const MAX_CHOICES = 20;

let made = 0;
const key = () => `new${++made}`;

export const blankChoice = (name = "", price = ""): DraftChoice => ({ key: key(), name, price, sold_out: false });

export const toDraft = (options: Option[], currency: string): DraftOption[] =>
  options.map((option) => ({
    ...option,
    key: option.id,
    choices: option.choices.map((choice) => ({ ...choice, key: choice.id, price: choice.price ? minorToDecimal(String(choice.price), currency) : "" })),
  }));

// Options to start from: what the shop already uses on other products, then the usual ones. Not those it already has.
export function suggestions(others: Option[][], currency: string, taken: DraftOption[]): DraftOption[] {
  const known = new Set(taken.map((option) => option.name.trim().toLowerCase()));
  const fresh = (option: DraftOption): DraftOption => ({ ...option, id: undefined, key: key(), choices: option.choices.map((choice) => ({ ...choice, id: undefined, key: key() })) });
  const usual: DraftOption[] = [
    { key: key(), name: "Size", kind: "one", choices: [blankChoice("Small"), blankChoice("Large")] },
    { key: key(), name: "Extras", kind: "any", choices: [blankChoice()] },
  ];
  return [...others.flatMap((options) => toDraft(options, currency)).map(fresh), ...usual].filter((option) => {
    const name = option.name.trim().toLowerCase();
    return !known.has(name) && known.add(name);
  });
}

// What the API takes, or what is wrong with it.
export function readOptions(json: string, currency: string): { options: Omit<Option, "id">[] } | { error: string } {
  const drafts = JSON.parse(json || "[]") as DraftOption[];
  const options = [];
  for (const { id, name, kind, choices } of drafts) {
    const filled = choices.filter((choice) => choice.name.trim());
    if (!name.trim()) return { error: "Give every option a name, like Size." };
    if (filled.length < (kind === "one" ? 2 : 1)) return { error: kind === "one" ? `${name} needs at least two choices.` : `${name} needs a choice.` };
    const priced = filled.map((choice) => ({ id: choice.id, name: choice.name.trim(), sold_out: choice.sold_out, price: extra(choice.price, currency) }));
    const wrong = priced.find((choice) => choice.price === null);
    if (wrong) return { error: `Enter what ${wrong.name} adds to the price, like 0.80, or leave it empty.` };
    options.push({ id, name: name.trim(), kind, choices: priced as (Omit<Option["choices"][number], "id"> & { id: string })[] });
  }
  return { options };
}

function extra(typed: string, currency: string): number | null {
  if (/^0*(\.0*)?$/.test(typed.trim())) return 0;
  const money = parseMoney(typed, currency);
  return money && Number(money.amountMinor);
}
