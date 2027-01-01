import type { Metadata, Viewport } from "next";
import Image from "next/image";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { Film } from "@/components/home/Film";
import { FreeOne } from "@/components/home/FreeOne";
import { PayingHero } from "@/components/home/PayingHero";
import { ShopWallet } from "@/components/home/ShopWallet";
import { StampPhone } from "@/components/home/StampPhone";
import { Actions } from "@/components/site/Actions";
import { AlwaysBurgundy } from "@/components/shell/ThemeProvider";
import { PublicFooter } from "@/components/site/PublicFooter";
import { PublicHeader } from "@/components/site/PublicHeader";
import { shared } from "@/lib/share";

// Written for one reader: the owner of a shop, whatever it sells. One idea, the same as the film's: big chains have an app
// that keeps people coming back, and now every shop can. Everything claimed here is something the app does today.
// It is always burgundy (AlwaysBurgundy), and opens on the moment of paying.

export const viewport: Viewport = { themeColor: "#1a0309" };

export const metadata: Metadata = {
  title: { absolute: "jwallet: big chain loyalty, for every shop" },
  ...shared("jwallet: big chain loyalty, for every shop", "Customers pay, earn and order ahead, all in one. Turn first-time customers into regulars, with no paper cards and no app to build."),
};

const STEPS = [
  ["Choose what regulars get", "Every 10th visit free, or some money back on each one. You set it, and you can change it any time."],
  ["Put your code on the counter", "Customers scan it and pay on their phone, by card or from a balance. Nothing to install, and no account needed."],
  ["They come back for the rest", "Every way of paying earns the stamp. Someone new types an email to keep theirs, and the free one is waiting when the card is full."],
] as const;

const COUNTER = [
  ["See if it works", "How many first-time customers came back within 30 days, and what the rewards cost you."],
  ["Bring back the quiet ones", "A message goes out by itself when someone stops coming, if they said you may write."],
  ["A till on any tablet", "Ring up a sale, add a tip, and let everyone on the team sign in with four digits."],
  ["Order ahead", "Your own online store. They pick a time, and you call out the number."],
  ["Passes and memberships", "Eight classes a month, or a wash a week. Members show it on their phone at the counter."],
  ["Paid into your bank", "Each payout lists the sales, refunds and fees inside it."],
] as const;

const CUSTOMERS = [
  ["Nothing to install", "They scan the code and pay. No app for each shop, no paper card, no phone number to give."],
  ["Every way of paying earns", "By card or from a balance, the stamp lands either way, and the free one comes off by itself."],
  ["All their shops together", "They see how far each card is and what waits at which shop, and split a bill to the cent."],
] as const;

const TITLE = "font-display text-[2.5rem] leading-[1] tracking-[-0.05em] text-balance md:text-[4rem]";
const WIDE = "mx-auto w-full max-w-6xl px-5";

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col overflow-x-clip">
      <AlwaysBurgundy />
      <PublicHeader over="picture" />
      <main className="flex-1">
        <PayingHero>
          <h1>
            {/* Three lines, one sentence. */}
            <span>Big chain </span>
            <span>loyalty, for </span>
            <span>every shop.</span>
          </h1>
          <p>Customers pay, earn and order ahead, all in one.</p>
          <Actions dark className="paying-ways" />
          <Film className="paying-film" />
        </PayingHero>

        <section aria-labelledby="how" className="bg-[linear-gradient(#26030f,#3d0a20_45%,#1a0309)] py-24 md:py-36">
          <div className={`${WIDE} grid items-center gap-16 lg:grid-cols-[1fr_26rem] lg:gap-24`}>
            <div>
              <h2 id="how" className={TITLE}>
                Turn <span className="whitespace-nowrap">first-time</span> customers into regulars.
              </h2>
              <ol className="mt-12 md:mt-16">
                {STEPS.map(([title, body], i) => (
                  <li key={title} className="reveal grid grid-cols-[3.5rem_1fr] border-t py-7">
                    <span aria-hidden className="font-display tabular text-primary text-[2.1rem] leading-8">
                      {i + 1}
                    </span>
                    <div>
                      <h3 className="text-xl font-semibold tracking-tight">{title}</h3>
                      <p className="text-muted-foreground mt-1.5 max-w-md text-lg text-pretty">{body}</p>
                    </div>
                  </li>
                ))}
              </ol>
            </div>
            <StampPhone />
          </div>
        </section>

        {/* The customer's reasons, or nobody would come back for the second stamp. */}
        <section aria-labelledby="customers" className="bg-[radial-gradient(60rem_44rem_at_75%_45%,#7a1a3f,#3d0a20_55%,#1a0309)] py-24 md:py-36">
          <div className={`${WIDE} grid items-center gap-16 lg:grid-cols-[1fr_30rem] lg:gap-20`}>
            <div>
              <h2 id="customers" className={TITLE}>
                Every shop&rsquo;s card, in one place.
              </h2>
              <Points points={CUSTOMERS} className="mt-10 max-w-md md:mt-14" />
            </div>
            <ShopWallet />
          </div>
        </section>

        {/* The one bright place on the page: what it costs, in the shop's own numbers. */}
        <section className="pink-paper py-24 md:py-32">
          <div className={WIDE}>
            <FreeOne />
            <p className="text-muted-foreground mt-12 max-w-3xl text-sm text-pretty">
              Card fee is the usual US online rate, 2.9% + 30¢ a sale, as published by Stripe, Square Plus and Shopify Basic in December 2026. A visit paid from a
              jwallet balance costs you 1.5%.
            </p>
          </div>
        </section>

        <section aria-labelledby="counter" className="pb-24 md:pb-36">
          {/* The real till, on a tablet. The words lie on the empty side of the picture, or above it on a phone. */}
          <div className="relative overflow-clip max-lg:flex max-lg:flex-col-reverse">
            <Image
              src="/art/home/till.webp"
              width={2560}
              height={1440}
              sizes="(min-width: 64rem) 100vw, 170vw"
              alt="A tablet at the counter of Fern & Field with a sale of five items on its screen, ready to charge $29.12."
              className="max-lg:ml-[-68vw] max-lg:w-[168vw] max-lg:max-w-none max-lg:mask-[linear-gradient(#0000,#000_12%,#000_88%,#0000)] lg:max-h-[56rem] lg:w-full lg:object-cover lg:object-right lg:mask-[linear-gradient(#0000,#000_14%,#000_82%,#0000)]"
            />
            <div className="z-1 px-5 pt-24 max-lg:-mb-4 lg:absolute lg:inset-y-0 lg:left-[6vw] lg:flex lg:w-[32vw] lg:flex-col lg:justify-center lg:p-0">
              <h2 id="counter" className={TITLE}>
                Everything behind the counter.
              </h2>
              <p className="text-muted-foreground mt-6 max-w-sm text-lg text-pretty">Payments, rewards and your till in one place, on what you already own.</p>
            </div>
          </div>
          <div className={`${WIDE} mt-16 grid items-end gap-16 md:mt-24 lg:grid-cols-[1fr_32rem] lg:gap-20`}>
            <Points points={COUNTER.slice(0, 3)} className="max-w-md" />
            <CollectedWidget />
          </div>
          <Points points={COUNTER.slice(3)} className={`${WIDE} mt-14 gap-x-12 sm:grid-cols-2 lg:grid-cols-3`} />
        </section>
      </main>

      <PublicFooter />
    </div>
  );
}

function Points({ points, className }: { points: readonly (readonly [string, string])[]; className?: string }) {
  return (
    <dl className={`grid gap-y-9 ${className ?? ""}`}>
      {points.map(([title, body]) => (
        <div key={title}>
          <dt className="text-xl font-semibold tracking-tight">{title}</dt>
          <dd className="text-muted-foreground mt-1.5 max-w-sm text-lg text-pretty">{body}</dd>
        </div>
      ))}
    </dl>
  );
}
