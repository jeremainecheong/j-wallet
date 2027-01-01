import type { Metadata } from "next";
import Image from "next/image";
import Link from "next/link";
import { notFound } from "next/navigation";
import { connection } from "next/server";
import { Soon } from "@/components/shell/Soon";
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
          <div>
            <h1>Good things for the home and garden.</h1>
            <p>Flowers come in on Tuesdays, the door opens at seven and we teach on Saturdays. Come by, or book from here.</p>
          </div>
          <Image
            src="/art/photos/shop-homegoods.webp"
            width={1000}
            height={1250}
            sizes="(min-width: 56rem) 34rem, 100vw"
            preload
            alt="Somebody in a navy apron waters a fern. The shelves hold white jugs, brushes, candles and folded linen."
          />
        </section>
        <Soon
          fallback={
            <>
              <div className={site.shelf} aria-busy="true" />
              <Goods />
            </>
          }
        >
          <Shelf>
            <Goods />
          </Shelf>
        </Soon>
      </main>
      <footer className={site.foot}>Fern &amp; Field is invented, like everyone in this demo. No real money moves.</footer>
    </div>
  );
}

const GOODS = [
  ["stoneware-vase", "Stoneware vase"],
  ["herb-pot", "Herb pot"],
  ["beeswax-candle", "Beeswax candle"],
  ["linen-tea-towel", "Linen tea towel"],
];

function Goods() {
  return (
    <section className={site.goods} aria-labelledby="goods">
      <h2 id="goods">On the shelves this week</h2>
      <ul>
        {GOODS.map(([file, name]) => (
          <li key={file}>
            <Image src={`/art/website/${file}.webp`} width={720} height={720} sizes="(min-width: 48rem) 17rem, 50vw" alt="" />
            {name}
          </li>
        ))}
      </ul>
    </section>
  );
}

const CARD: ButtonStyle = { ...PLAIN, layout: "card" };

async function Shelf({ children }: { children: React.ReactNode }) {
  await connection(); // the codes are new in every world
  const codes = await demoGet<Record<string, string>>("/website").catch(() => ({}) as Record<string, string>);
  if (!codes["tree-fund"]) {
    return (
      <>
        <p className={site.closed}>The shop is being set up. Come back in a few minutes.</p>
        {children}
      </>
    );
  }
  return (
    <>
      <section className={site.shelf} aria-label="Book and buy">
        <div>
          <Image src="/art/photos/shop-florist.webp" width={1000} height={1250} sizes="(min-width: 48rem) 33rem, 100vw" alt="Somebody ties white and yellow flowers into a bunch at a workbench." />
          <BuyButton code={codes["wreath-class"]} style={{ ...CARD, label: "Book a place" }} />
        </div>
        <div>
          <Image src="/art/website/wildflower-honey.webp" width={720} height={720} sizes="(min-width: 48rem) 33rem, 100vw" alt="A jar of honey." />
          <BuyButton code={codes["harvest-box"]} style={{ ...CARD, label: "Buy the box" }} />
        </div>
      </section>
      {children}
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
