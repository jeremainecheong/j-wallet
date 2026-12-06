import { FlaskConical } from "lucide-react";
import { Badge } from "@/components/ui/badge";

export function SandboxBadge() {
  return (
    <Badge variant="warning" title="Stripe sandbox and test money only">
      <FlaskConical /> Sandbox
    </Badge>
  );
}
