import { ShopMark } from "@/components/brand/ShopMark";
import { shopColours } from "@/components/rewards/ShopPanel";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

// A gift card as you would hold it: the shop's colours and a ribbon with the shop's mark for its knot. What came with it is
// written underneath.
export function GiftFace({
  shop,
  amount,
  fromName = "",
  toName = "",
  message = "",
  className,
}: {
  shop: string;
  // Null when that is nobody's business but its owner's.
  amount: string | null;
  fromName?: string;
  toName?: string;
  message?: string;
  className?: string;
}) {
  const { card, ink, tile } = shopLook(shop);
  const words = Boolean(message || fromName || toName);
  return (
    <div className={cn("rise-in @container", className)} data-testid="gift-face">
      <section
        aria-label={`Gift card for ${shop}`}
        className="relative isolate flex aspect-[1.586] flex-col justify-between overflow-clip rounded-[4.5cqw] p-[6.5cqw] shadow-[inset_0_0_0_1px_color-mix(in_srgb,currentColor_12%,transparent)]"
        style={shopColours(shop)}
      >
        <span aria-hidden className="absolute inset-y-0 right-[16cqw] -z-1 w-[5cqw]" style={{ background: tile === card ? ink : tile }} />
        <ShopMark name={shop} className="absolute top-1/2 right-[9.5cqw] size-[18cqw] -translate-y-1/2 text-[9cqw] shadow-[0_0_0_1.2cqw_var(--ground)]" />
        <div className="max-w-[62cqw]">
          <p className="text-[max(1rem,4.2cqw)] leading-tight font-semibold text-balance break-words">{shop}</p>
          <p className="text-[max(0.875rem,3.2cqw)]">Gift card</p>
        </div>
        {amount && (
          <p className="tabular max-w-[66cqw] text-[13cqw] leading-none font-[650] tracking-[-0.045em]" data-testid="gift-amount">
            {amount}
          </p>
        )}
      </section>
      {words && (
        <div className="mt-6 space-y-2 px-1 md:mt-8">
          {toName && <p className="text-muted-foreground break-words">For {toName}</p>}
          {message && <p className="font-display text-[1.5rem] leading-snug text-pretty break-words whitespace-pre-line md:text-[1.9rem]">{message}</p>}
          {fromName && <p className="text-muted-foreground break-words">From {fromName}</p>}
        </div>
      )}
    </div>
  );
}
