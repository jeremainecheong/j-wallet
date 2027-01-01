import { ShopMark } from "@/components/brand/ShopMark";
import { Card, CardContent } from "@/components/ui/card";
import { cn } from "@/lib/utils";

// Who it is from, the one figure or word that matters, and what can be done about it.
export function Panel({ shop, title, headline, lead, children }: { shop: string; title: string; headline: string; lead: React.ReactNode; children?: React.ReactNode }) {
  return (
    <Card className={cn("surface overflow-hidden border-0 pt-0", !children && "pb-0")}>
      <div className="bg-brand stitched relative space-y-6 px-6 pt-6 pb-7 text-white">
        <div className="flex items-center gap-3">
          <ShopMark name={shop} className="size-10 text-base" />
          <div className="min-w-0">
            <h1 className="truncate font-medium">{shop}</h1>
            <p className="tabular truncate text-sm text-white/70">{title}</p>
          </div>
        </div>
        <div>
          <p className="tabular big-text:text-[11vw] text-[2.9rem] leading-none font-semibold tracking-[-0.035em]">{headline}</p>
          <p className="mt-3 text-sm text-pretty text-white/75">{lead}</p>
        </div>
      </div>
      {children && <CardContent>{children}</CardContent>}
    </Card>
  );
}
