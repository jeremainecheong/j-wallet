import { Check, X } from "@/components/icons";
import { Time } from "@/components/Time";
import { payoutSteps, type Step } from "@/lib/merchant/payOut";
import { cn } from "@/lib/utils";

const WAITING: Record<string, string> = { sent: "Getting ready now", paid: "Not yet", back: "On its way back now" };

// The way from the balance to the bank, with the time of each step.
export function PayoutProgress({ payout }: { payout: Parameters<typeof payoutSteps>[0] }) {
  const steps = payoutSteps(payout);
  return (
    <ol aria-label="Progress" className="text-sm">
      {steps.map((step, i) => (
        <li key={step.key} className="flex gap-3" aria-current={step.state === "now" ? "step" : undefined}>
          <span className="flex flex-col items-center">
            <Mark state={step.state} />
            {i < steps.length - 1 && <span className={cn("w-px flex-1", steps[i + 1].state === "next" ? "bg-border" : "bg-foreground/40")} aria-hidden />}
          </span>
          <span className={cn("grid gap-0.5 pb-5", i === steps.length - 1 && "pb-0")}>
            <span className={cn("font-medium", step.state === "next" && "text-muted-foreground")}>{step.label}</span>
            <span className="text-muted-foreground text-xs">
              {step.at ? (
                <>
                  {step.expected && "Expected by "}
                  <Time at={step.at} />
                </>
              ) : (
                (WAITING[step.key] ?? "Not yet")
              )}
            </span>
          </span>
        </li>
      ))}
    </ol>
  );
}

function Mark({ state }: { state: Step["state"] }) {
  const base = "grid size-5 shrink-0 place-items-center rounded-full [&_svg]:size-3";
  if (state === "done") return <span className={cn(base, "bg-primary text-primary-foreground")}><Check aria-hidden /></span>;
  if (state === "problem") return <span className={cn(base, "bg-destructive text-white")}><X aria-hidden /></span>;
  return (
    <span className={cn(base, "border-2", state === "now" ? "border-primary" : "border-border")} aria-hidden>
      {state === "now" && <span className="bg-primary size-1.5 rounded-full motion-safe:animate-pulse" />}
    </span>
  );
}
