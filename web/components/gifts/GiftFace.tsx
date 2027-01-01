import { ShopMark } from "@/components/brand/ShopMark";
import { Gift } from "@/components/icons";

// A gift card as something you hold: the shop's coin, what is on it, and the words that came with it.
export function GiftFace({
  shop,
  amount,
  note,
  fromName = "",
  toName = "",
  message = "",
  heading: Heading = "h1",
  children,
}: {
  shop: string;
  // Null when that is nobody's business but its owner's.
  amount: string | null;
  note: string;
  fromName?: string;
  toName?: string;
  message?: string;
  heading?: "h1" | "p";
  children?: React.ReactNode;
}) {
  const words = Boolean(message || fromName || toName);
  return (
    <section aria-label="Gift card" className="bg-brand stitched ring-foil rise-in relative isolate overflow-hidden rounded-[2rem] text-white" data-testid="gift-face">
      <div className="p-6">
        <div className="flex items-center gap-3">
          <ShopMark name={shop} className="size-12 text-lg" />
          <Heading id="gift-title" tabIndex={-1} className="min-w-0 flex-1 text-balance break-words outline-none">
            <span className="block text-sm text-white/75">Gift card</span>
            <span className="block font-medium">{shop}</span>
          </Heading>
          <Gift className="size-7 shrink-0 text-white/80" aria-hidden />
        </div>
        {amount && (
          <p className="tabular big-text:text-[13vw] mt-9 text-[3.4rem] leading-none font-semibold tracking-[-0.035em]" data-testid="gift-amount">
            {amount}
          </p>
        )}
        <p className="mt-3 text-sm text-pretty text-white/80">{note}</p>
      </div>
      {words && (
        <div className="mx-6 space-y-2 border-t border-white/15 pt-5 pb-7">
          {toName && <p className="text-sm break-words text-white/75">For {toName}</p>}
          {message && <p className="text-lg leading-snug font-medium text-pretty break-words whitespace-pre-line">{message}</p>}
          {fromName && <p className="text-sm break-words text-white/75">From {fromName}</p>}
        </div>
      )}
      {children}
    </section>
  );
}
