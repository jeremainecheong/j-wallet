import { Minus, Plus, Trash } from "@/components/icons";
import { Button } from "@/components/ui/button";

// One less, how many, one more. what names it for screen readers; removable shows that one less takes it away.
export function Stepper({ value, onChange, max, min = 1, what, removable = false }: { value: number; onChange: (value: number) => void; max: number; min?: number; what: string; removable?: boolean }) {
  const last = removable && value === 1;
  return (
    <div className="border-input flex h-14 shrink-0 items-center rounded-full border px-1.5">
      <Button type="button" variant="ghost" size="icon" className="size-11 rounded-full" aria-label={last ? `Remove ${what}` : `One ${what} less`} disabled={!last && value <= min} onClick={() => onChange(value - 1)}>
        {last ? <Trash /> : <Minus />}
      </Button>
      <span className="tabular w-7 text-center font-semibold" aria-live="polite">
        {value}
      </span>
      <Button type="button" variant="ghost" size="icon" className="size-11 rounded-full" aria-label={`One ${what} more`} disabled={value >= max} onClick={() => onChange(value + 1)}>
        <Plus />
      </Button>
    </div>
  );
}
