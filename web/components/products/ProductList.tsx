import { ArtIcon } from "@/components/art-icons";
import { restMoney } from "@/lib/merchant/format";
import { sections } from "@/lib/products/choices";
import type { Product } from "@/lib/products/types";
import { percent, rateFor, UNTAXED, type TaxSettings } from "@/lib/tax";
import { Photo } from "./Photo";
import { ProductDialog } from "./ProductForm";
import { StockButton } from "./StockButton";

const about = ({ options }: Product) => options.map(({ name }) => name).join(", ");

// Named only where it differs from the shop's usual rate.
const ownRate = ({ tax_rate }: Product, tax: TaxSettings) => {
  const rate = rateFor(tax, tax_rate);
  if (rate?.id === rateFor(tax, null)?.id) return null;
  return tax_rate === UNTAXED ? "no tax" : rate && `${rate.name} ${percent(rate.percent_ppm)}`;
};

// The shop's one list. Everyone who sells may say what is left; changing it takes a manager.
export function ProductList({ products, currency, tax, mayEdit, mayCount }: { products: Product[]; currency: string; tax: TaxSettings; mayEdit: boolean; mayCount: boolean }) {
  return (
    <section>
      <div className="flex items-center justify-between gap-4 pb-4">
        <h2 className="font-display text-2xl">
          {products.length} {products.length === 1 ? "item" : "items"}
        </h2>
        {mayEdit && <ProductDialog currency={currency} tax={tax} products={products} />}
      </div>
      {products.length === 0 ? (
        <div className="flex flex-col items-center border-t px-6 pt-10 pb-12 text-center">
          <ArtIcon name="bag" className="mb-5 size-40" />
          <p className="text-muted-foreground max-w-sm text-pretty">
            {mayEdit ? "Start with the five things you sell most. Anything else can be typed as an amount." : "A manager can add what this shop sells."}
          </p>
        </div>
      ) : (
        sections(products).map((section) => (
          <div key={section.name}>
            {section.name && <h3 className="border-t pt-8 pb-3 text-[1.15rem] font-semibold tracking-tight">{section.name}</h3>}
            <ul className="divide-y border-t">
              {section.products.map((product) => (
                <li key={product.id} className="big-text:flex-wrap flex items-center gap-4 py-2.5">
                  {product.photo && <Photo id={product.photo} className="size-14 shrink-0 rounded-[0.875rem]" />}
                  {/* On a phone the name has the width to itself, and what is left stands beside the price. */}
                  <div className="big-text:basis-full flex min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-1 sm:flex-nowrap sm:gap-x-4">
                    <div className="max-sm:contents sm:min-w-0 sm:flex-1">
                      <p className="font-medium break-words max-sm:w-full">{product.name}</p>
                      <p className="text-muted-foreground text-sm">
                        <span className="tabular">{restMoney(product.price, currency)}</span>
                        {ownRate(product, tax) && <span>, {ownRate(product, tax)}</span>}
                        {about(product) && <span className="max-sm:hidden">, {about(product)}</span>}
                      </p>
                    </div>
                    {mayCount && <StockButton product={product} />}
                  </div>
                  {mayEdit && <ProductDialog currency={currency} tax={tax} product={product} products={products} />}
                </li>
              ))}
            </ul>
          </div>
        ))
      )}
    </section>
  );
}
