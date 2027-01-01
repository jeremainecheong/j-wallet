import { ShopMark } from "@/components/brand/ShopMark";
import { Clock, MapPin } from "@/components/icons";
import { Photo } from "@/components/products/Photo";
import type { StoreFront } from "@/graphql/store";
import { openText, weekLines } from "@/lib/store/times";
import { cn } from "@/lib/utils";

export const mapLink = (address: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}`;

// The shop's window: its picture, its coin, and whether it is open.
export function StoreHeader({ store, now }: { store: StoreFront; now: string }) {
  const { merchantName, photoId, address, about } = store;
  return (
    <header className="space-y-5">
      <div className={cn("bg-brand relative isolate flex min-h-52 flex-col justify-end overflow-hidden rounded-[2rem] p-6 md:min-h-64 md:p-8", photoId ? "text-[#fff]" : "stitched")}>
        {photoId && (
          <>
            <Photo id={photoId} eager className="absolute inset-0 -z-10 size-full" />
            <div aria-hidden className="absolute inset-0 -z-10 bg-gradient-to-t from-[#0f1210]/95 via-[#0f1210]/65 to-[#0f1210]/10" />
          </>
        )}
        <div className="flex items-end gap-4">
          <ShopMark name={merchantName} className="size-16 shrink-0 text-2xl md:size-20 md:text-3xl" />
          <div className="min-w-0">
            <h1 className="font-display text-3xl leading-[1.05] text-balance break-words md:text-5xl">{merchantName}</h1>
            <p className="mt-1.5 flex items-center gap-1.5 text-sm font-medium opacity-85" data-testid="store-open">
              <Clock className="size-4 shrink-0" aria-hidden /> {openText(store, now)}
            </p>
          </div>
        </div>
      </div>
      <div className="flex flex-wrap items-start gap-x-8 gap-y-3 px-1 text-sm">
        {about && <p className="max-w-prose basis-full text-base text-pretty whitespace-pre-line">{about}</p>}
        {address && (
          <a href={mapLink(address)} target="_blank" rel="noreferrer" className="flex min-h-8 items-center gap-2 font-medium underline-offset-4 hover:underline">
            <MapPin className="size-4 shrink-0" aria-hidden /> {address}
          </a>
        )}
        <details className="group">
          <summary className="flex min-h-8 cursor-pointer items-center gap-2 font-medium underline-offset-4 hover:underline">
            <Clock className="size-4 shrink-0" aria-hidden /> Opening hours
          </summary>
          <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-6 gap-y-1">
            {weekLines(store.hours).map(({ days, times }) => (
              <div key={days} className="contents">
                <dt className="text-muted-foreground">{days}</dt>
                <dd className="tabular">{times}</dd>
              </div>
            ))}
          </dl>
        </details>
      </div>
    </header>
  );
}
