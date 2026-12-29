import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Suspense } from "react";
import { Coin } from "@/components/brand/Coin";
import { PrintBar } from "@/components/links/PrintBar";
import { QrImage } from "@/components/links/QrImage";
import { Lockup } from "@/components/shell/Logo";
import { paymentLink } from "@/lib/buyer/paymentLink";
import { formatMoney } from "@/lib/money";
import { siteOrigin } from "@/lib/origin";
import { qrFor } from "@/lib/qr";

export const metadata: Metadata = { title: "Poster", robots: { index: false } };

// One sheet of paper for the counter, the window or the market stall. It says only what the link's page says, so it needs
// no sign-in and can be printed from any computer.
export default function PosterPage({ params }: { params: Promise<{ code: string }> }) {
  return (
    <div className="min-h-dvh bg-neutral-200 print:min-h-0 print:bg-white dark:bg-neutral-900">
      <PrintBar />
      <Suspense fallback={null}>
        <Poster params={params} />
      </Suspense>
    </div>
  );
}

async function Poster({ params }: { params: Promise<{ code: string }> }) {
  const [link, origin] = await Promise.all([params.then(({ code }) => paymentLink(code)), siteOrigin()]);
  if (!link) notFound();
  const url = `${origin}/pay/${link.code}`;
  return (
    <main className="poster mx-auto flex max-w-[210mm] flex-col items-center bg-white px-[8%] py-[7%] text-center text-neutral-950 shadow-2xl sm:aspect-[210/297] print:shadow-none">
      <Coin name={link.merchantName} className="size-20 text-3xl" />
      <p className="mt-4 text-xl font-medium">{link.merchantName}</p>
      <h1 className="font-display mt-6 text-5xl leading-[1.05] text-balance break-words max-sm:text-4xl">{link.title}</h1>
      <p className="tabular mt-4 text-3xl font-semibold">{link.amount ? formatMoney(link.amount) : "Pay what you like"}</p>
      <div className="my-auto w-full max-w-[104mm] py-8">
        <QrImage qr={qrFor(url)} label={`QR code for ${url}`} />
      </div>
      <p className="font-display text-3xl">Scan to pay</p>
      <p className="mt-2 text-lg text-neutral-600">Point your phone camera at the code. Any card works, no app needed.</p>
      <p className="mt-6 font-mono text-sm break-all text-neutral-600">{url.replace(/^https?:\/\//, "")}</p>
      <Lockup className="mt-8 h-5 text-neutral-950" />
    </main>
  );
}
