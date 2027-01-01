import { ShopMark } from "@/components/brand/ShopMark";
import { ChevronDownIcon } from "@/components/icons";
import { Photo } from "@/components/products/Photo";
import type { StoreFront } from "@/graphql/store";
import { shopLook } from "@/lib/shopLook";
import { openText, weekLines } from "@/lib/store/times";
import { DoorSign } from "./DoorSign";

export const mapLink = (address: string) => `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent(address)}`;

// The shop's window: its picture, its name, and whether it is open. A shop without a picture shows its own colours.
export function StoreHeader({ store, now }: { store: StoreFront; now: string }) {
  const { merchantName, photoId, address, about, closesAt, pausedUntil } = store;
  const { card, ink } = shopLook(merchantName);
  return (
    <header className="bg-vault relative grid overflow-hidden rounded-[1.75rem] md:min-h-95 md:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
      {photoId ? (
        <Photo id={photoId} eager className="h-50 w-full object-cover md:order-last md:h-full" />
      ) : (
        <div aria-hidden className="grid h-36 place-items-center md:order-last md:h-full" style={{ background: card, color: ink }}>
          <ShopMark name={merchantName} className="hidden size-36 text-7xl md:grid" />
        </div>
      )}
      {/* In the window on a phone; on a computer it hangs over the name, which leaves it that much room. */}
      <DoorSign open={!pausedUntil && closesAt !== null} className="absolute top-0 right-4 z-1 w-27 md:right-[calc(46.5%+2.25rem)] md:w-52" />
      <div className="flex min-w-0 flex-col px-5 pb-6 md:justify-end md:p-11 md:pt-26">
        <ShopMark name={merchantName} className="relative -mt-9 size-17 text-3xl ring-4 ring-(--vault) md:mt-0" />
        <h1 className="font-display mt-4 text-[2.6rem] leading-[0.92] text-balance break-words md:text-[4.25rem]">{merchantName}</h1>
        {about && <p className="mt-3 max-w-prose text-pretty whitespace-pre-line md:text-[1.05rem]">{about}</p>}
        <div className="mt-4 flex flex-wrap items-start gap-x-6 gap-y-1">
          <details className="group">
            <summary className="focus-visible:ring-ring/50 flex min-h-8 cursor-pointer list-none items-center gap-1 rounded-md font-semibold outline-none hover:underline focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden" aria-label={`${openText(store, now)}. Opening hours`}>
              <span data-testid="store-open">{openText(store, now)}</span>
              <ChevronDownIcon className="size-4 transition-transform group-open:rotate-180" aria-hidden />
            </summary>
            <dl className="mt-2 grid grid-cols-[auto_1fr] gap-x-6 gap-y-1">
              {weekLines(store.hours).map(({ days, times }) => (
                <div key={days} className="contents">
                  <dt className="text-vault-muted">{days}</dt>
                  <dd className="tabular">{times}</dd>
                </div>
              ))}
            </dl>
          </details>
          {address && (
            <a href={mapLink(address)} target="_blank" rel="noreferrer" className="flex min-h-8 items-center underline-offset-4 hover:underline">
              {address}
            </a>
          )}
        </div>
      </div>
    </header>
  );
}
