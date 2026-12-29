import { Minus, Plus, Trash } from "@/components/icons";
import { Button } from "@/components/ui/button";

// One less, how many, one more. what names it for screen readers; removable shows that one less takes it away.
export function Stepper({ value, onChange, max, min = 1, what, removable = false }: { value: number; onChange: (value: number) => void; max: number; min?: number; what: string; removable?: boolean }) {
  const last = removable && value === 1;
  return (
    <div className="flex shrink-0 items-center gap-1">
      <Button type="button" variant="outline" size="icon" className="size-10" aria-label={last ? `Remove ${what}` : `One ${what} less`} disabled={!last && value <= min} onClick={() => onChange(value - 1)}>
        {last ? <Trash /> : <Minus />}
      </Button>
      <span className="tabular w-8 text-center font-semibold" aria-live="polite">
        {value}
      </span>
      <Button type="button" variant="outline" size="icon" className="size-10" aria-label={`One ${what} more`} disabled={value >= max} onClick={() => onChange(value + 1)}>
        <Plus />
      </Button>
    </div>
  );
}
