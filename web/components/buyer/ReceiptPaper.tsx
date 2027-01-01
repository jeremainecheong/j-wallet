import { ShopMark } from "@/components/brand/ShopMark";
import { hash } from "@/lib/engrave";
import { cn } from "@/lib/utils";

// A printed receipt: white paper with a torn edge in either theme, because paper is paper.
export function ReceiptPaper({
  name,
  coin,
  amount,
  rows,
  reference,
  stamp,
  className,
}: {
  name: string;
  coin: React.ReactNode;
  amount: string;
  rows: [string, React.ReactNode][];
  reference: string;
  stamp?: string;
  className?: string;
}) {
  return (
    <div className={cn("drop-shadow-[0_18px_24px_oklch(0_0_0/0.18)] print:drop-shadow-none", className)}>
      <div className="receipt-edge relative bg-[#fdfdfc] px-6 pt-7 pb-10 text-neutral-900">
        <div className="flex flex-col items-center text-center">
          {coin}
          <p className="mt-3 max-w-full truncate font-medium">{name}</p>
          <p className="mt-1 text-[2.4rem] big-text:text-[12vw] leading-tight font-figure">{amount}</p>
        </div>
        <dl className="mt-5 border-y border-dashed border-neutral-300 py-3 text-sm">
          {rows.map(([label, value]) => (
            <div key={label} className="big-text:flex-wrap big-text:gap-x-3 big-text:gap-y-0 flex justify-between gap-6 py-1.5">
              <dt className="big-text:shrink shrink-0 text-neutral-600">{label}</dt>
              <dd className="ml-auto min-w-0 text-right font-medium break-words">{value}</dd>
            </div>
          ))}
        </dl>
        {/* The number is as wide as the bars above it, as on a real label, so its last letters never stand on a line of their own. */}
        <div className="@container mt-5">
          <Bars seed={reference} />
          <p className="mt-2 text-center font-mono text-[min(4.55cqi,0.875rem)] leading-5 whitespace-nowrap text-neutral-600 big-text:text-xs big-text:break-all big-text:whitespace-normal">{reference}</p>
        </div>
        {stamp && <Stamp text={stamp} className="absolute top-8 right-4" />}
      </div>
    </div>
  );
}

export const ReceiptCoin = ({ name }: { name: string }) => <ShopMark name={name} className="size-16 text-2xl" />;

// Bars drawn from the reference, so each receipt has its own. Decoration, not a scannable code.
function Bars({ seed }: { seed: string }) {
  const bars: { x: number; w: number }[] = [];
  for (let x = 0, i = 0; x < 236; i++) {
    const h = hash(`${seed}${i}`);
    const w = 1 + (h % 4);
    bars.push({ x, w });
    x += w + 1.5 + ((h >>> 8) % 3);
  }
  return (
    <svg viewBox="0 0 240 34" className="h-9 w-full" preserveAspectRatio="none" aria-hidden>
      {bars.map(({ x, w }) => (
        <rect key={x} x={x} width={w} height="34" fill="#161a17" />
      ))}
    </svg>
  );
}

// The shop's rubber stamp: green for paid, blue for money that came back.
function Stamp({ text, className }: { text: string; className?: string }) {
  const paid = text === "Paid";
  return (
    <span
      aria-hidden
      style={{ "--lean": paid ? "14deg" : "9deg" } as React.CSSProperties}
      className={cn("stamp rubber rounded-[0.45rem] border-[2.5px] border-current px-2 pt-1 pb-1.5 font-display leading-none uppercase", paid ? "text-xl text-[#33603f]" : "text-sm text-[#1f2e4a]", className)}
    >
      {text}
    </span>
  );
}
