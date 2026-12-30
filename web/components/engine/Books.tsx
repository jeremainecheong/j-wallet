import { Check as Tick, X } from "@/components/icons";
import { usd } from "@/components/demo/LiveFeed";
import type { Burst, Check } from "@/lib/demo/burst";
import { cn } from "@/lib/utils";

const count = (n: number) => n.toLocaleString("en-US");

const SAY: Record<Check["name"], { title: string; found: (check: Check) => string; how: (check: Check) => string }> = {
  total: {
    title: "No money appeared or vanished",
    found: ({ found }) => usd(found),
    how: ({ expected }) => `The twelve wallets started with ${usd(expected)} between them when this world began.`,
  },
  recount: {
    title: "Every balance can be worked out again from nothing",
    found: ({ found, expected }) => `${found} of ${expected}`,
    how: ({ looked_at }) => `All ${count(looked_at)} lines ever written for these wallets, added up again, against the balances we keep.`,
  },
  once: {
    title: "What was paid is exactly what people were told",
    found: ({ found, expected }) => `${count(found)} of ${count(expected)}`,
    how: () => "One transfer in the database for each payment that got a yes. None missing, none twice.",
  },
  balanced: {
    title: "Every payment took from one what it gave to another",
    found: ({ found, expected }) => `${count(found)} of ${count(expected)}`,
    how: ({ looked_at }) => `${count(looked_at)} lines, two for each payment, and each pair adds up to zero.`,
  },
  floor: {
    title: "Nobody spent money they did not have",
    found: ({ found }) => `${usd(found)} at the lowest`,
    how: ({ looked_at }) => `The poorest anybody was, in ${count(looked_at)} looks while the payments ran.`,
  },
};

// The books after a burst, on paper: what was asked, what the database answered, and the question itself.
export function Books({ burst }: { burst: Burst | null }) {
  const proof = burst?.proof;
  const { figures } = burst ?? {};
  const wrong = (proof?.filter((check) => !check.ok).length ?? 0) + (figures?.mixed_up ?? 0) + (figures?.failed ?? 0);
  return (
    <div className="bg-[#fdfdfc] px-5 py-7 text-neutral-900 shadow-[0_30px_60px_-30px_oklch(0_0_0/0.8)] sm:px-9 sm:py-10">
      <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-1 border-b border-neutral-900 pb-4">
        <h3 className="font-display text-xl sm:text-2xl">{!proof ? (burst?.state === "failed" ? "This burst broke off" : "Checked when the burst ends") : wrong === 0 ? "The books are right" : "Something does not add up"}</h3>
        <p className="font-mono text-xs text-neutral-600">{burst ? `burst ${burst.id}` : ""}</p>
      </div>
      <ul>
        {(Object.keys(SAY) as Check["name"][]).map((name, i) => {
          const check = proof?.find((one) => one.name === name);
          const { title, found, how } = SAY[name];
          return (
            <li key={name} className="border-b border-neutral-200 py-4 last:border-0 last:pb-0">
              <div className="flex gap-3">
                <span aria-hidden className={cn("mt-0.5 grid size-5 shrink-0 place-items-center rounded-full", !check ? "border border-dashed border-neutral-400" : check.ok ? "bg-neutral-900 text-white" : "bg-red-700 text-white")}>
                  {check && (check.ok ? <Tick className="size-3" /> : <X className="size-3" />)}
                </span>
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-baseline justify-between gap-x-6 gap-y-0.5">
                    <p className="font-medium">{title}</p>
                    {check && (
                      <p key={burst!.id} className="tabular view-in font-semibold" style={{ animationDelay: `${i * 90}ms` }}>
                        <span className="sr-only">{check.ok ? "Right: " : "Wrong: "}</span>
                        {found(check)}
                      </p>
                    )}
                  </div>
                  {check && (
                    <>
                      <p className="mt-0.5 text-sm text-pretty text-neutral-600">{how(check)}</p>
                      <details className="mt-1.5 text-sm">
                        <summary className="w-fit cursor-pointer rounded text-neutral-600 underline decoration-neutral-300 underline-offset-4 outline-none hover:text-neutral-900 focus-visible:ring-2 focus-visible:ring-neutral-900">
                          The question we asked the database
                        </summary>
                        <pre tabIndex={0} className="mt-2 overflow-x-auto bg-neutral-100 p-4 font-mono text-xs leading-relaxed text-neutral-800">
                          {check.sql}
                        </pre>
                      </details>
                    </>
                  )}
                </div>
              </div>
            </li>
          );
        })}
      </ul>
    </div>
  );
}
