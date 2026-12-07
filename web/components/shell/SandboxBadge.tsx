import { FlaskConical } from "@/components/icons";
import { Badge } from "@/components/ui/badge";
import { cn } from "@/lib/utils";

export function SandboxBadge({ className }: { className?: string }) {
  return (
    <Badge variant="gold" className={cn("font-semibold", className)} title="Stripe sandbox and test money only">
      <FlaskConical /> Sandbox
    </Badge>
  );
}
