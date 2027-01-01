import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { ShopMark } from "@/components/brand/ShopMark";
import { PrintBar } from "@/components/links/PrintBar";
import { QrImage } from "@/components/links/QrImage";
import { Lockup } from "@/components/shell/Logo";
import { Soon } from "@/components/shell/Soon";
import { storeFront } from "@/lib/buyer/store";
import { siteOrigin } from "@/lib/origin";
import { qrFor } from "@/lib/qr";

export const metadata: Metadata = { title: "Poster", robots: { index: false } };

// One sheet for the window or the tables. It says only what the store's page says, so it needs no sign-in.
export default function StorePosterPage({ params }: { params: Promise<{ slug: string }> }) {
  return (
    <div className="min-h-dvh bg-neutral-200 print:min-h-0 print:bg-white dark:bg-neutral-900">
      <PrintBar />
      <Soon fallback={null}>
        <Poster params={params} />
      </Soon>
    </div>
  );
}

async function Poster({ params }: { params: Promise<{ slug: string }> }) {
  const [store, origin] = await Promise.all([params.then(({ slug }) => storeFront(slug)), siteOrigin()]);
  if (!store) notFound();
  const url = `${origin}/s/${store.slug}`;
  return (
    <main className="poster mx-auto flex max-w-[210mm] flex-col items-center bg-white px-[8%] py-[7%] text-center text-neutral-950 shadow-2xl sm:aspect-[210/297] print:shadow-none">
      <ShopMark name={store.merchantName} className="size-20 text-3xl" />
      <p className="mt-4 text-xl font-medium">{store.merchantName}</p>
      <h1 className="font-display mt-6 text-6xl leading-[0.92] text-balance max-sm:text-4xl">Skip the queue.</h1>
      <div className="my-auto w-full max-w-[104mm] py-8">
        <QrImage qr={qrFor(url)} label={`QR code for ${url}`} />
      </div>
      <p className="font-display text-3xl">Scan, order, pick up</p>
      <p className="mt-2 text-lg text-neutral-600">Point your phone camera at the code. No app and no account needed.</p>
      <p className="mt-6 font-mono text-sm break-all text-neutral-600">{url.replace(/^https?:\/\//, "")}</p>
      <Lockup className="mt-8 h-5 text-[#455d49]" />
    </main>
  );
}
