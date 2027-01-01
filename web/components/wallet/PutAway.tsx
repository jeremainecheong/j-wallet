import { ShopMark } from "@/components/brand/ShopMark";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

// Something just paid: the shop's card drops into the wallet, and the leather says what happened (children).
export function PutAway({ shop, children, className }: { shop: string; children: React.ReactNode; className?: string }) {
  const { card, ink } = shopLook(shop);
  return (
    <div className={cn("leather leather-low mx-auto", className)} style={{ "--rows": 1, "--show": "0.6rem" } as React.CSSProperties}>
      <div className="relative">
        <span aria-hidden className="leather-back" />
        <div aria-hidden className="leather-cards">
          <div className="leather-card put-away" style={{ "--i": 0, background: card, color: ink } as React.CSSProperties}>
            <div className="leather-strip">
              <ShopMark name={shop} className="size-8 text-lg" />
              <span className="min-w-0 flex-1 truncate text-left text-[1.05rem] font-semibold tracking-tight">{shop}</span>
            </div>
          </div>
        </div>
        <div className="leather-front text-center">{children}</div>
      </div>
    </div>
  );
}
