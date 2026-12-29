import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { LIMITS } from "@/lib/billing/plans";
import type { Billing } from "@/lib/billing/types";
import { cn } from "@/lib/utils";

// What the plan has room for, and how much of it is taken.
export function Limits({ limits }: { limits: Billing["limits"] }) {
  return (
    <Card>
      <CardHeader>
        <CardTitle>
          <h2>Room on your plan</h2>
        </CardTitle>
        <CardDescription>Need more? A bigger plan makes room right away.</CardDescription>
      </CardHeader>
      <CardContent>
        <ul className="grid gap-6">
          {limits.map(({ name, used, maximum }) => (
            <li key={name} className="grid gap-2">
              <p className="flex items-baseline justify-between text-sm">
                <span>{LIMITS[name] ?? name}</span>
                <span className="tabular text-muted-foreground">
                  <span className="text-foreground font-semibold">{used ?? 0}</span>
                  {maximum === null ? ", no limit" : ` of ${maximum}`}
                </span>
              </p>
              {maximum !== null && <Slots used={used ?? 0} maximum={maximum} />}
            </li>
          ))}
        </ul>
      </CardContent>
    </Card>
  );
}

// One slot each, like a coin tray, while there are few enough to count.
function Slots({ used, maximum }: { used: number; maximum: number }) {
  if (maximum > 10) {
    return (
      <div className="bg-muted h-2 overflow-clip rounded-full" aria-hidden>
        <div
          className={cn("h-full rounded-full", used >= maximum ? "bg-warning" : "bg-primary")}
          style={{ width: `${Math.min(1, used / maximum) * 100}%` }}
        />
      </div>
    );
  }
  return (
    <div className="flex gap-1" aria-hidden>
      {Array.from({ length: maximum }, (_, i) => (
        <span key={i} className={cn("h-2 flex-1 rounded-full", i < used ? (used >= maximum ? "bg-warning" : "bg-primary") : "bg-muted")} />
      ))}
    </div>
  );
}
