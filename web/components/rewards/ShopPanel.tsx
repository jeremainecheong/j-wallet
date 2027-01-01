import { ShopMark } from "@/components/brand/ShopMark";
import { shopLook } from "@/lib/shopLook";
import { cn } from "@/lib/utils";

// The shop's own colours for whatever lies on its card: text, buttons, switches and lines.
export function shopColours(name: string | null | undefined): React.CSSProperties {
  const { card, ink } = shopLook(name);
  const mix = (part: number) => `color-mix(in srgb, ${ink} ${part}%, ${card})`;
  return {
    background: card,
    color: ink,
    "--ground": card,
    "--foreground": ink,
    "--muted-foreground": mix(84),
    "--primary": ink,
    "--primary-foreground": card,
    "--ring": ink,
    "--input": mix(42),
    "--border": mix(22),
    "--background": card,
    "--muted": mix(9),
    "--destructive": "#a3130f",
  } as React.CSSProperties;
}

/** Paper bits to celebrate with: the shop's own two colours and two of ours. */
export function shopBits(name: string | null | undefined): string[] {
  const { tile, tileInk } = shopLook(name);
  return [tile, tileInk, "#455d49", "#c6d8e6"];
}

// The shop's card, large: the moment after paying. line goes under its name, words are what the visit means.
export function ShopPanel({ name, line, words, children, className, ...props }: { name: string; line?: string | null; words: string; children?: React.ReactNode } & React.ComponentProps<"section">) {
  return (
    <section {...props} className={cn("flex flex-col gap-7 rounded-[1.75rem] p-6 @3xl:min-h-130 @3xl:p-10", className)} style={shopColours(name)}>
      <div className="flex items-center gap-3.5">
        <ShopMark name={name} className="size-12 text-xl" />
        <div className="min-w-0">
          <p className="truncate text-[1.05rem] font-semibold">{name}</p>
          {line && <p>{line}</p>}
        </div>
      </div>
      {children}
      <p className="font-display order-last mt-auto text-[2.1rem] leading-[0.95] text-balance @3xl:text-[3.25rem]">{words}</p>
    </section>
  );
}
