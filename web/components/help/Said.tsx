import { Time } from "@/components/Time";
import { cn } from "@/lib/utils";

/** One message. mine: written by whoever is looking. note: only staff see it. */
export function Said({ who, at, mine, note = false, children }: { who: string; at: string; mine: boolean; note?: boolean; children: string }) {
  return (
    <li className={cn("flex flex-col gap-1.5", mine ? "items-end" : "items-start")}>
      <p className="text-muted-foreground px-1 text-xs">
        {who}, <Time at={Date.parse(at) / 1000} />
      </p>
      <p
        className={cn(
          "max-w-[85%] rounded-3xl px-5 py-3.5 text-[0.95rem] leading-6 wrap-anywhere whitespace-pre-wrap",
          note ? "border-foreground/40 border border-dashed" : mine ? "bg-primary text-primary-foreground" : "bg-vault",
        )}
      >
        {children}
      </p>
    </li>
  );
}
