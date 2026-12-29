import type { Metadata } from "next";
import Link from "next/link";
import { notFound } from "next/navigation";
import { connection } from "next/server";
import { Suspense } from "react";
import { BuyButton } from "@/components/website/BuyButton";
import { demoEnabled } from "@/lib/demo/config";
import { demoGet } from "@/lib/demo/server";
import { PLAIN, type ButtonStyle } from "@/lib/embed/snippet";
import site from "./site.module.css";

export const metadata: Metadata = { title: { absolute: "Fern & Field" }, robots: { index: false } };

// A website that is not ours: Fern & Field's own, with its own type and colours, and the same button any shop would paste in.
export default function ExampleWebsite() {
  if (!demoEnabled) notFound();
  return (
    <div className={site.page}>
      <aside aria-label="About this page" className={site.note}>
        An example website. Press a button, pay with a test card, then{" "}
        <Link href="/demo">walk in as the shop</Link> to find the order.
      </aside>
      <header className={site.top}>
        <p className={site.name}>Fern &amp; Field</p>
        <p>Open today, 7 to 4</p>
      </header>
      <main className={site.main}>
        <section className={site.hero}>
          <h1>Good things for the home and garden.</h1>
          <p>Flowers come in on Tuesdays, the door opens at seven and we teach on Saturdays. Come by, or book from here.</p>
        </section>
        <Suspense fallback={<div className={site.shelf} aria-busy="true" />}>
          <Shelf />
        </Suspense>
      </main>
      <footer className={site.foot}>Fern &amp; Field is invented, like everyone in this demo. No real money moves.</footer>
    </div>
  );
}

const CARD: ButtonStyle = { ...PLAIN, layout: "card" };

async function Shelf() {
  await connection(); // the codes are new in every world
  const codes = await demoGet<Record<string, string>>("/website").catch(() => ({}) as Record<string, string>);
  if (!codes["tree-fund"]) return <p className={site.closed}>The shop is being set up. Come back in a few minutes.</p>;
  return (
    <>
      <section className={site.shelf} aria-label="Book and buy">
        <BuyButton code={codes["wreath-class"]} style={{ ...CARD, label: "Book a place" }} />
        <BuyButton code={codes["harvest-box"]} style={{ ...CARD, label: "Buy the box" }} />
      </section>
      <section className={site.tips}>
        <div>
          <h2>Help us plant a tree?</h2>
          <p>Every cent goes to the street tree fund.</p>
        </div>
        <BuyButton code={codes["tree-fund"]} style={{ ...PLAIN, look: "outline", label: "Give to the fund" }} />
      </section>
    </>
  );
}
