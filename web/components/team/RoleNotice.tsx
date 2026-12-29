import { ArtIcon } from "@/components/art-icons";
import { Card, CardContent } from "@/components/ui/card";

// In place of a page the member's role does not open.
export function RoleNotice({ children }: { children: React.ReactNode }) {
  return (
    <Card>
      <CardContent className="flex flex-col items-center gap-3 py-12 text-center">
        <ArtIcon name="shield" className="text-foreground/80" />
        <p className="font-medium text-pretty">{children}</p>
        <p className="text-muted-foreground text-sm">Ask one of them if you need something here.</p>
      </CardContent>
    </Card>
  );
}
