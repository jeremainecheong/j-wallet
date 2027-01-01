import Link from "next/link";
import { ArrowRight, Download } from "@/components/icons";
import { Button } from "@/components/ui/button";

const STEPS = [
  "In WordPress open Plugins, Add New, Upload Plugin, and choose the file.",
  "Activate it, then open WooCommerce, Settings, Payments, jwallet.",
  "Paste a test key from API keys and save. The rest connects itself.",
];

// For a shop whose website already has a cart. It needs no payment links.
export function WooCommerce({ api }: { api: string }) {
  return (
    <section className="grid grid-cols-1 gap-x-14 gap-y-8 border-t pt-10 md:grid-cols-2" aria-labelledby="woocommerce">
      <div>
        <h2 id="woocommerce" className="font-display text-[2.1rem] leading-[1.06] text-balance">
          Running a WooCommerce shop?
        </h2>
        <p className="text-muted-foreground mt-3 max-w-md text-pretty">
          Add jwallet to the checkout you already have. Orders, refunds and disputes stay the same in both places, and while you test it only your
          staff can see it.
        </p>
        <div className="mt-6 flex flex-wrap gap-2">
          <Button asChild>
            <a href="/downloads/jwallet-for-woocommerce.zip" download>
              <Download /> Download the plugin
            </a>
          </Button>
          <Button asChild variant="ghost">
            <Link href="/docs/woocommerce">
              Read the guide <ArrowRight />
            </Link>
          </Button>
        </div>
      </div>
      <div className="grid content-center gap-4">
        <ol className="list-decimal space-y-2 pl-5">
          {STEPS.map((step) => (
            <li key={step} className="text-pretty">
              {step}
            </li>
          ))}
        </ol>
        <p className="text-muted-foreground text-sm">
          jwallet address for the settings: <span className="text-foreground font-mono break-all">{api}</span>
        </p>
      </div>
    </section>
  );
}
