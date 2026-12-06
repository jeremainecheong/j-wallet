import { FlaskConical } from "@/components/icons";
import { Badge } from "@/components/ui/badge";

export function SandboxBadge() {
  return (
    <Badge variant="warning" title="Stripe sandbox and test money only">
      <FlaskConical /> Sandbox
    </Badge>
  );
}
