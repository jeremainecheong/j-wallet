import { ShopMark } from "@/components/brand/ShopMark";
import { Lockup } from "@/components/shell/Logo";
import { qrFor } from "@/lib/qr";
import { PrintBar } from "./PrintBar";
import { QrImage } from "./QrImage";

export function PosterStage({ children }: { children: React.ReactNode }) {
  return (
    <div className="min-h-dvh bg-neutral-200 print:min-h-0 print:bg-white dark:bg-neutral-900">
      <PrintBar />
      {children}
    </div>
  );
}

// One sheet of paper for the counter, the window or the market stall. It says only what the page behind the code says,
// so it needs no sign-in and can be printed from any computer.
export function PosterSheet({ shop, title, price, url, call, note }: { shop: string; title: string; price: string; url: string; call: string; note: string }) {
  return (
    <main className="poster mx-auto flex max-w-[210mm] flex-col items-center bg-white px-[8%] py-[7%] text-center text-neutral-950 shadow-2xl sm:aspect-[210/297] print:shadow-none">
      <ShopMark name={shop} className="size-20 text-3xl" />
      <p className="mt-4 text-xl font-medium">{shop}</p>
      <h1 className="font-display mt-6 text-5xl leading-[1.05] text-balance break-words max-sm:text-4xl">{title}</h1>
      <p className="tabular mt-4 text-3xl font-semibold">{price}</p>
      <div className="my-auto w-full max-w-[104mm] py-8">
        <QrImage qr={qrFor(url)} label={`QR code for ${url}`} />
      </div>
      <p className="font-display text-3xl">{call}</p>
      <p className="mt-2 text-lg text-neutral-600">{note}</p>
      <p className="mt-6 font-mono text-sm break-all text-neutral-600">{url.replace(/^https?:\/\//, "")}</p>
      <Lockup className="mt-8 h-5 text-neutral-950" />
    </main>
  );
}
