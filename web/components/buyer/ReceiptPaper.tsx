import { ShopMark } from "@/components/brand/ShopMark";
import { hash, rosetteFor, rosettePath } from "@/lib/engrave";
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
    <div className={cn("drop-shadow-[0_18px_24px_oklch(0_0_0/0.18)]", className)}>
      <div className="receipt-edge relative bg-[#fdfdfc] px-6 pt-7 pb-10 text-neutral-900">
        <div className="flex flex-col items-center text-center">
          {coin}
          <p className="mt-3 max-w-full truncate font-medium">{name}</p>
          <p className="tabular mt-1 text-[2.4rem] big-text:text-[12vw] leading-tight font-semibold tracking-tight">{amount}</p>
        </div>
        <dl className="mt-5 border-y border-dashed border-neutral-300 py-3 text-sm">
          {rows.map(([label, value]) => (
            <div key={label} className="big-text:flex-wrap big-text:gap-x-3 big-text:gap-y-0 flex justify-between gap-6 py-1.5">
              <dt className="big-text:shrink shrink-0 text-neutral-600">{label}</dt>
              <dd className="ml-auto min-w-0 text-right font-medium break-words">{value}</dd>
            </div>
          ))}
        </dl>
        <Bars seed={reference} />
        <p className="mt-2 text-center font-mono text-xs break-all text-neutral-600">{reference}</p>
        {stamp && <Seal text={stamp} className="absolute top-5 right-4" />}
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
    <svg viewBox="0 0 240 34" className="mt-5 h-9 w-full" preserveAspectRatio="none" aria-hidden>
      {bars.map(({ x, w }) => (
        <rect key={x} x={x} width={w} height="34" fill="#3a0519" />
      ))}
    </svg>
  );
}

function Seal({ text, className }: { text: string; className?: string }) {
  return (
    <span aria-hidden className={cn("stamp grid size-22 place-items-center text-neutral-900", className)}>
      <svg viewBox="-50 -50 100 100" className="absolute inset-0 size-full" fill="none" stroke="currentColor">
        <circle r="47" strokeWidth="2.5" />
        <path d={rosettePath({ ...rosetteFor(text), depth: 0.12 }, 43, 10)} strokeWidth="0.8" strokeOpacity="0.55" />
      </svg>
      <span className="relative bg-[#fdfdfc] px-1.5 text-sm font-bold tracking-[0.12em] uppercase">{text}</span>
    </span>
  );
}
