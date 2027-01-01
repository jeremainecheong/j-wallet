import { ShopMark } from "@/components/brand/ShopMark";
import { Photo } from "@/components/products/Photo";
import { restMoney } from "@/lib/merchant/format";
import type { Product } from "@/lib/products/types";
import { shopLook } from "@/lib/shopLook";
import type { StoreSettings } from "@/lib/store/types";

// The first screen of a shop's store, small: the same window and the same items, drawn in parts of its own width.
export function StorePreview({ name, store, items, currency }: { name: string; store: Pick<StoreSettings, "photo" | "about" | "address"> | null; items: Product[]; currency: string }) {
  const { card, ink } = shopLook(name);
  const shown = [...items].sort((a, b) => Number(!a.photo) - Number(!b.photo)).slice(0, 4);
  return (
    <div aria-hidden className="@container text-foreground relative overflow-hidden rounded-[1.25rem] border bg-background select-none">
      <div className="aspect-[16/10] overflow-hidden px-[3.4cqw]">
        <div className="flex h-[6.4cqw] items-center gap-[1.1cqw] text-[1.55cqw] font-semibold tracking-tight">
          <ShopMark name={name} className="size-[3cqw] text-[1.8cqw]" />
          {name}
        </div>
        <div className="bg-accent grid h-[31cqw] grid-cols-[1.15fr_1fr] grid-rows-[minmax(0,1fr)] overflow-hidden rounded-[2.2cqw]">
          <div className="flex min-w-0 flex-col justify-end p-[2.6cqw]">
            <ShopMark name={name} className="size-[5cqw] text-[3cqw]" />
            <p className="font-display mt-[1.2cqw] line-clamp-2 text-[4.4cqw] leading-[0.92]">{name}</p>
            {store?.about && <p className="mt-[1cqw] line-clamp-2 text-[1.35cqw] leading-snug">{store.about}</p>}
            {store?.address && <p className="mt-[1cqw] truncate text-[1.35cqw] font-semibold">{store.address}</p>}
          </div>
          {store?.photo ? (
            <Photo id={store.photo} eager className="size-full object-cover" />
          ) : (
            <div className="grid place-items-center" style={{ background: card, color: ink }}>
              <ShopMark name={name} className="size-[12cqw] text-[7cqw]" />
            </div>
          )}
        </div>
        <ul className="mt-[2.4cqw] grid grid-cols-4 gap-[1.6cqw]">
          {shown.map((item) => (
            <li key={item.id} className="min-w-0 text-[1.45cqw] leading-tight">
              {item.photo ? <Photo id={item.photo} className="bg-shelf aspect-square w-full rounded-[1.4cqw]" /> : <div className="bg-accent aspect-square rounded-[1.4cqw]" />}
              <p className="mt-[1cqw] truncate font-semibold">{item.name}</p>
              <p className="tabular text-muted-foreground">{restMoney(item.price, currency)}</p>
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
