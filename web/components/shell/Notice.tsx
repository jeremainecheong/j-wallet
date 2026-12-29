import { Coin } from "@/components/brand/Coin";

// A full-page message (nothing here, something broke) with a coin rolled to a stop beside it.
export function Notice({ title, children, actions }: { title: string; children: React.ReactNode; actions: React.ReactNode }) {
  return (
    <main className="bg-vault relative isolate grid min-h-dvh place-items-center overflow-hidden px-6 py-16">
      <div className="max-w-md text-center">
        <span className="roll-to-rest mx-auto mb-10 block w-fit">
          <Coin name="jwallet" finish="silver" className="size-28 text-[2.6rem]" />
        </span>
        <h1 className="font-display text-[2.5rem] leading-[1.1] text-balance md:text-5xl">{title}</h1>
        <p className="text-vault-muted mx-auto mt-5 max-w-sm text-pretty">{children}</p>
        <div className="mt-9 flex flex-wrap justify-center gap-3">{actions}</div>
      </div>
    </main>
  );
}
