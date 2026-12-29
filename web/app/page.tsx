import Image from "next/image";
import Link from "next/link";
import { ArrowRight, ArrowUpRight } from "@/components/icons";
import { CollectedWidget } from "@/components/home/CollectedWidget";
import { PayTabs } from "@/components/home/PayTabs";
import { PlayPhone } from "@/components/home/PlayPhone";
import { StrikeCoin } from "@/components/home/StrikeCoin";
import { ReceiptCoin, ReceiptPaper } from "@/components/buyer/ReceiptPaper";
import { LogoMark, Wordmark } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { Button } from "@/components/ui/button";

// "Engraved silver" landing: black-and-white studio photographs of money (coins, engraved notes, a vault door) with the
// product standing in them. The photographs in public/art/money-* are clean plates; every word and control is real HTML.
// The hero and the closing band are photographs with fixed light and dark tones, so they keep their own text colours
// in either theme; the white middle sections follow the theme.

const footerLinks = [
  {
    title: "Wallet",
    links: [
      ["Open your wallet", "/wallet"],
      ["Activity", "/wallet?view=activity"],
      ["Cards", "/wallet?view=cards"],
    ],
  },
  {
    title: "Merchants",
    links: [
      ["Dashboard", "/dashboard"],
      ["Payouts", "/dashboard/payouts"],
      ["Disputes", "/dashboard/disputes"],
      ["Developer docs", "/docs"],
    ],
  },
] as const;

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col">
      {/* Hero: engraved note paper above, a still life of silver coins and notes below, the wallet standing among them. */}
      <section className="relative isolate overflow-clip bg-[#e2e1df] text-neutral-950">
        <Image src="/art/money-hero.webp" alt="" fill priority sizes="100vw" className="-z-10 object-cover object-[center_62%]" />
        <header className="relative z-30 mx-auto flex h-18 max-w-6xl items-center gap-3 px-5">
          <Link href="/" className="flex items-center gap-2.5" aria-label="jwallet home">
            <LogoMark className="size-9" />
            <Wordmark className="text-[1.3rem]" />
          </Link>
          <SandboxBadge className="hidden text-neutral-700 sm:inline-flex" />
          <nav className="ml-auto flex items-center gap-1 text-[0.95rem]">
            <Link href="/dashboard" className="hidden rounded-full px-3 py-2 text-neutral-700 hover:text-neutral-950 sm:block">
              Merchants
            </Link>
            <Button asChild className="ml-2 bg-neutral-950 text-white hover:bg-neutral-800">
              <Link href="/wallet">Open wallet</Link>
            </Button>
          </nav>
        </header>

        <div className="relative z-10 mx-auto flex max-w-6xl flex-col items-center px-5 pt-14 text-center md:pt-20">
          <h1 className="font-display rise-in text-[3.6rem] leading-[0.95] text-balance sm:text-7xl md:text-[6.5rem]">
            Pay in one tap.
            <br />
            See every cent.
          </h1>
          <p className="rise-in mt-6 max-w-md text-lg text-pretty text-neutral-700 md:text-xl" style={{ "--i": 1 } as React.CSSProperties}>
            One wallet for your balance and your cards.
          </p>
          <div className="rise-in mt-9 flex flex-wrap justify-center gap-3" style={{ "--i": 2 } as React.CSSProperties}>
            <Button asChild size="xl" className="bg-neutral-950 text-white hover:bg-neutral-800">
              <Link href="/wallet">
                Open your wallet <ArrowRight />
              </Link>
            </Button>
            <Button
              asChild
              size="xl"
              variant="outline"
              className="border-neutral-950/80 bg-white/40 text-neutral-950 backdrop-blur hover:bg-white/70 hover:text-neutral-950 dark:border-neutral-950/80 dark:bg-white/40 dark:hover:bg-white/70"
            >
              <Link href="/dashboard">Merchant dashboard</Link>
            </Button>
          </div>

          <div className="rise-in mt-12 mb-12 md:mt-14 md:mb-16" style={{ "--i": 3 } as React.CSSProperties}>
            <PlayPhone />
          </div>
        </div>

        <div className="pointer-events-none absolute inset-x-0 bottom-0 h-24 bg-gradient-to-t from-[#141414] to-transparent" />
      </section>

      <main className="flex-1">
        {/* Buyers: what you get, one tab at a time, beside a macro of a coin stack on an engraved note. */}
        <section className="reveal mx-auto grid max-w-6xl items-center gap-12 px-5 py-24 md:grid-cols-[46fr_54fr] md:gap-16 md:py-32">
          <div>
            <PayTabs />
            <Button asChild size="xl" className="mt-10">
              <Link href="/wallet">
                Open your wallet <ArrowRight />
              </Link>
            </Button>
          </div>
          <div className="relative pb-14 md:pb-10" aria-hidden>
            <Image
              src="/art/money-coins.webp"
              alt=""
              width={1254}
              height={1254}
              sizes="(min-width: 768px) 560px, 100vw"
              className="aspect-[1/1.04] w-full rounded-[2rem] object-cover"
            />
            <ReceiptPaper
              className="absolute right-3 bottom-0 w-64 rotate-[5deg] md:-left-12 md:right-auto md:w-72 md:-rotate-6"
              name="Osteria Lume"
              coin={<ReceiptCoin name="Osteria Lume" />}
              amount="$64.00"
              rows={[
                ["Order", "#1004"],
                ["Paid with", "jwallet balance"],
              ]}
              reference="JW 1004 6400"
              stamp="Paid"
            />
          </div>
        </section>

        <section className="reveal mx-auto max-w-6xl px-5 pb-24 md:pb-32">
          <StrikeCoin />
        </section>

        {/* Sellers: one figure that matters, over a fanned stack of engraved notes. */}
        <section className="reveal mx-auto max-w-6xl px-5 pb-28 md:pb-36">
          <div className="flex flex-col justify-between gap-4 md:flex-row md:items-end">
            <h2 className="font-display text-[2.6rem] leading-[1.05] text-balance md:text-[3.25rem]">For the people you sell to.</h2>
            <p className="text-muted-foreground max-w-sm text-[1.05rem] text-pretty md:pb-2 md:text-right">
              Share a link, get paid, refund in a click and watch your payouts land.
            </p>
          </div>
          <div className="relative isolate mt-10 overflow-hidden rounded-[2rem] bg-neutral-900">
            <Image
              src="/art/money-notes.webp"
              alt=""
              width={1536}
              height={640}
              sizes="(min-width: 1152px) 1120px, 100vw"
              className="absolute inset-0 -z-10 h-full w-full object-cover object-left"
            />
            <div className="flex min-h-[34rem] items-end justify-center p-5 md:min-h-[30rem] md:items-center md:justify-end md:p-14">
              <div className="flex flex-col items-start gap-4">
                <CollectedWidget />
                <Link
                  href="/dashboard"
                  className="group inline-flex items-center gap-1.5 rounded-full bg-black/45 px-4 py-2 text-sm font-medium text-white backdrop-blur hover:bg-black/60"
                >
                  Open the merchant dashboard
                  <ArrowUpRight className="size-4 transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
                </Link>
              </div>
            </div>
          </div>
        </section>
      </main>

      {/* Closing: the vault door, falling into the footer. */}
      <footer className="relative isolate overflow-hidden bg-[#0b0d0d] text-white">
        <Image src="/art/money-vault.webp" alt="" fill sizes="100vw" className="-z-10 object-cover object-[78%_center] opacity-60 md:opacity-100" />
        <div className="absolute inset-x-0 bottom-0 -z-10 h-[45%] bg-gradient-to-t from-[#0b0d0d] from-40% to-transparent" />
        <div className="reveal mx-auto flex max-w-6xl flex-col items-start px-5 pt-28 pb-48 md:pt-40 md:pb-64">
          <h2 className="font-display text-[3rem] leading-[1] text-balance md:text-[5rem]">
            Your money,
            <br />
            under lock and key.
          </h2>
          <p className="mt-5 max-w-md text-lg text-white/75">Every payment, refund and payout accounted for. Open your wallet in under a minute.</p>
          <div className="mt-9 flex flex-wrap gap-3">
            <Button asChild size="xl" className="bg-white text-neutral-950 hover:bg-white/90">
              <Link href="/wallet">Open your wallet</Link>
            </Button>
            <Button
              asChild
              size="xl"
              variant="outline"
              className="border-white/70 bg-transparent text-white hover:bg-white/10 hover:text-white dark:border-white/70 dark:bg-transparent dark:hover:bg-white/10"
            >
              <Link href="/dashboard">Merchant dashboard</Link>
            </Button>
          </div>
        </div>

        <div className="mx-auto grid max-w-6xl gap-10 px-5 pb-12 md:grid-cols-[1fr_auto]">
          <div>
            <div className="flex items-center gap-3">
              <LogoMark className="size-11" />
              <Wordmark className="text-2xl" />
            </div>
            <p className="mt-4 text-sm text-white/60">Sandbox demo. No real money moves.</p>
          </div>
          <nav className="grid grid-cols-2 gap-10 text-sm sm:gap-16" aria-label="Footer">
            {footerLinks.map((column) => (
              <div key={column.title}>
                <p className="font-semibold">{column.title}</p>
                <ul className="mt-3 space-y-2">
                  {column.links.map(([label, href]) => (
                    <li key={href}>
                      <Link href={href} className="text-white/60 hover:text-white">
                        {label}
                      </Link>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </nav>
          <p className="text-xs text-white/40 md:col-span-2">© 2026 jwallet</p>
        </div>
      </footer>
    </div>
  );
}
