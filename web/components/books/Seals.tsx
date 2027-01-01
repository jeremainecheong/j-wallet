import { cn } from "@/lib/utils";

export type Payment = { name: string; cents: number };

export const HONEST: Payment[] = [
  { name: "Ana", cents: 1250 },
  { name: "Ben", cents: 480 },
  { name: "Chloe", cents: 3600 },
  { name: "Dev", cents: 925 },
  { name: "Ella", cents: 1999 },
  { name: "Finn", cents: 640 },
  { name: "Grace", cents: 5500 },
  { name: "Hugo", cents: 315 },
];

const dollars = (cents: number) => `$${(cents / 100).toFixed(2)}`;
export const text = ({ name, cents }: Payment) => `${name} paid ${dollars(cents)}`;
// Enough to see that two differ.
export const short = (hash: string) => hash.replace(/[^a-z0-9]/gi, "").slice(0, 3).toUpperCase();

// The seals over some payments, the one for all of them at the top. Those that are not among the known ones are filled in.
export function Seals({ rows, known, big = false }: { /** From the payments up. */ rows: string[][]; known: Set<string> | null; big?: boolean }) {
  const width = rows[0]?.length ?? 0;
  return (
    <div aria-hidden className={big ? "space-y-2 sm:space-y-4" : "space-y-3"}>
      {rows.toReversed().map((row, i, all) => (
        <div key={all.length - i} className="grid gap-1" style={{ gridTemplateColumns: `repeat(${width}, minmax(0, 1fr))` }}>
          {row.map((hash, place) => {
            const under = 2 ** (all.length - 1 - i);
            const span = Math.min(under, width - place * under);
            return (
              <div key={place} className="flex justify-center" style={{ gridColumn: `span ${span}` }}>
                <span
                  // One after the other, from the payment up to the top.
                  style={{ transitionDelay: big ? `${(all.length - 1 - i) * 320}ms` : undefined }}
                  className={cn(
                    "flex w-full items-center justify-center rounded-md border font-mono transition-colors duration-500 motion-reduce:transition-none",
                    big ? "h-9 max-w-16 text-xs big-text:h-[8vw] big-text:text-[2.9vw] sm:h-12 sm:rounded-lg sm:text-sm" : "h-8 max-w-14 text-[0.7rem] big-text:h-[7vw] big-text:text-[2.7vw] sm:h-9 sm:text-xs",
                    known && !known.has(hash) && "border-transparent bg-[#ff9a8a] text-[#1f2e4a]",
                  )}
                >
                  {short(hash)}
                </span>
              </div>
            );
          })}
        </div>
      ))}
    </div>
  );
}
