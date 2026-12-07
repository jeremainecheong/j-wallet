import Image from "next/image";
import Link from "next/link";
import { ArrowRight, ArrowUpRight, BookOpen, Gavel, LayoutDashboard, Scale, ShieldCheck, Wallet } from "@/components/icons";
import { Logo, LogoMark } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";
import { ThemeToggle } from "@/components/shell/ThemeToggle";
import { Button } from "@/components/ui/button";

// Sample journals of the kinds the ledger writes: the ticker under the hero.
const postings = [
  ["wallet_payment", "buyer:wallet", "merchant:pending", "42.50"],
  ["card_top_up", "stripe:clearing", "buyer:wallet", "100.00"],
  ["capture", "merchant:pending", "merchant:available", "189.00"],
  ["refund", "merchant:available", "buyer:wallet", "18.00"],
  ["transfer", "buyer:wallet", "buyer:wallet", "35.00"],
  ["payout", "merchant:available", "stripe:payouts", "2,485.00"],
  ["dispute_hold", "merchant:available", "merchant:held", "1,200.00"],
];

const ops = [
  { href: "/recon", label: "Reconciliation", icon: Scale, body: "Where our ledger and Stripe disagree, by age and owner." },
  { href: "/disputes", label: "Disputes", icon: Gavel, body: "Chargebacks by evidence deadline, with every money movement." },
  { href: "/ledger", label: "Ledger lookup", icon: BookOpen, body: "Every journal and posting for a payment, order or wallet." },
];

const guarantees = [
  ["Idempotent", "Retries reuse the same key"],
  ["Double-entry", "Every cent posted out and in"],
  ["Reconciled", "Checked against Stripe"],
  ["Signed", "Webhooks you can verify"],
];

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col">
      <section className="bg-vault relative isolate overflow-hidden">
        <Image
          src="/art/hero-card.webp"
          alt=""
          width={1536}
          height={1024}
          priority
          className="absolute right-0 bottom-0 -z-10 h-[40%] w-auto max-w-none object-cover opacity-60 md:top-0 md:h-full md:opacity-95 md:[mask-image:linear-gradient(to_right,transparent,black_30%)]"
        />
        <div className="absolute inset-x-0 bottom-0 -z-10 h-40 bg-gradient-to-t from-[var(--vault)] to-transparent" />
        <header className="mx-auto flex h-18 max-w-6xl items-center gap-3 px-5">
          <Logo className="text-vault-foreground" />
          <SandboxBadge className="border-gold/30 bg-gold/10 text-gold" />
          <nav className="ml-auto flex items-center gap-1 text-sm">
            <Link href="/dashboard" className="text-vault-muted hover:text-vault-foreground hidden rounded-full px-3 py-2 sm:block">
              Merchants
            </Link>
            <Link href="/recon" className="text-vault-muted hover:text-vault-foreground hidden rounded-full px-3 py-2 sm:block">
              Ops
            </Link>
            <span className="text-vault-foreground [&_button:hover]:text-vault-foreground [&_button:hover]:bg-white/10">
              <ThemeToggle />
            </span>
          </nav>
        </header>

        <div className="mx-auto max-w-6xl px-5 pt-12 pb-72 md:pt-24 md:pb-40">
          <p className="rise-in text-gold flex items-center gap-2 text-sm font-medium tracking-[0.14em] uppercase">
            <span className="bg-gold h-px w-8" aria-hidden /> Marketplace payments
          </p>
          <h1
            className="font-display rise-in mt-6 max-w-3xl text-[3.4rem] leading-[0.95] text-balance sm:text-7xl md:text-[6.25rem]"
            style={{ "--i": 1 } as React.CSSProperties}
          >
            Pay in one tap. <em className="text-foil pr-2">Settle to the cent.</em>
          </h1>
          <p className="text-vault-muted rise-in mt-7 max-w-xl text-lg text-pretty" style={{ "--i": 2 } as React.CSSProperties}>
            Buyers pay from a stored balance or a card. Merchants get orders, captures, refunds and signed webhooks. Every cent
            lands in a double-entry ledger that reconciles against Stripe.
          </p>
          <div className="rise-in mt-10 flex flex-wrap gap-3" style={{ "--i": 3 } as React.CSSProperties}>
            <Button asChild size="xl" variant="gold">
              <Link href="/wallet">
                Open your wallet <ArrowRight />
              </Link>
            </Button>
            <Button asChild size="xl" variant="vault">
              <Link href="/dashboard">Merchant dashboard</Link>
            </Button>
          </div>
        </div>

        <LedgerTicker />
      </section>

      <main className="mx-auto w-full max-w-6xl flex-1 px-5 py-20 md:py-28">
        <div className="max-w-2xl">
          <p className="text-gold-ink text-sm font-semibold tracking-[0.14em] uppercase">One ledger, three desks</p>
          <h2 className="font-display mt-3 text-5xl leading-[1.02] text-balance md:text-6xl">
            Whoever touches the money <em>sees the same cent.</em>
          </h2>
        </div>

        <div className="mt-14 grid gap-5 lg:grid-cols-5">
          <Link
            href="/wallet"
            className="group bg-vault ring-foil pressable relative isolate flex min-h-[30rem] flex-col overflow-hidden rounded-[2rem] p-8 lg:col-span-3"
          >
            <Image
              src="/art/wallet.webp"
              alt=""
              width={800}
              height={800}
              className="absolute -right-24 -bottom-24 -z-10 w-[24rem] max-w-none opacity-90 [mask-image:radial-gradient(closest-side,black_62%,transparent)] transition-transform duration-500 group-hover:-translate-y-2 group-hover:rotate-[-2deg] motion-reduce:transition-none sm:-right-16 sm:w-[30rem] sm:opacity-100"
            />
            <DeskLabel icon={Wallet} label="Buyers" />
            <h3 className="font-display mt-5 max-w-sm text-4xl leading-tight">A wallet that pays in one tap.</h3>
            <p className="text-vault-muted mt-3 max-w-xs text-pretty">
              Balance, saved cards, sandbox top-ups and sending money to other buyers. Checkout picks your default and goes.
            </p>
            <MiniBalance />
            <span className="text-gold mt-auto inline-flex items-center gap-1.5 pt-8 font-medium">
              Open the wallet <ArrowUpRight className="size-4 transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
            </span>
          </Link>

          <Link
            href="/dashboard"
            className="group bg-card pressable relative flex min-h-[30rem] flex-col overflow-hidden rounded-[2rem] p-8 lg:col-span-2"
          >
            <DeskLabel icon={LayoutDashboard} label="Merchants" light />
            <h3 className="font-display mt-5 text-4xl leading-tight">Orders in, payouts out.</h3>
            <p className="text-muted-foreground mt-3 text-pretty">
              Checkout links, captures and refunds that never double-charge, signed webhooks and payouts you can trace.
            </p>
            <MiniBars />
            <span className="text-primary mt-auto inline-flex items-center gap-1.5 pt-8 font-medium">
              Open the dashboard <ArrowUpRight className="size-4 transition-transform group-hover:translate-x-0.5 group-hover:-translate-y-0.5" />
            </span>
          </Link>
        </div>

        <div className="border-border/70 mt-10 grid gap-2 border-t pt-6 md:grid-cols-3 md:gap-8">
          {ops.map((item) => (
            <Link key={item.href} href={item.href} className="group hover:bg-card pressable flex flex-col rounded-[1.75rem] p-7 transition-colors md:px-2 md:hover:px-7">
              <item.icon className="text-gold-ink size-6" />
              <span className="text-muted-foreground mt-6 text-xs font-semibold tracking-[0.14em] uppercase">Operations</span>
              <span className="mt-1 flex items-center gap-1.5 text-xl font-semibold tracking-tight">
                {item.label}
                <ArrowRight className="size-4 opacity-0 transition-all group-hover:translate-x-0.5 group-hover:opacity-100" />
              </span>
              <span className="text-muted-foreground mt-2 text-[0.95rem] text-pretty">{item.body}</span>
            </Link>
          ))}
        </div>

        <section className="bg-vault ring-foil relative isolate mt-20 overflow-hidden rounded-[2rem] px-8 py-12 md:px-14 md:py-16">
          <div className="grid items-center gap-10 md:grid-cols-[1.3fr_1fr]">
            <div>
              <ShieldCheck className="text-gold size-6" />
              <h2 className="font-display mt-5 text-4xl leading-tight text-balance md:text-5xl">
                Retry anything. <em className="text-foil">Nothing moves twice.</em>
              </h2>
              <p className="text-vault-muted mt-4 max-w-lg text-pretty">
                Every money-moving request carries an idempotency key that is reused when the outcome was unknown, so a retry
                never charges, captures or refunds twice.
              </p>
            </div>
            <dl className="grid gap-px sm:grid-cols-2 overflow-hidden rounded-2xl bg-white/10">
              {guarantees.map(([title, body]) => (
                <div key={title} className="bg-[var(--vault)] p-5">
                  <dt className="text-gold text-lg font-semibold tracking-tight">{title}</dt>
                  <dd className="text-vault-muted mt-1 text-sm">{body}</dd>
                </div>
              ))}
            </dl>
          </div>
        </section>
      </main>

      <footer className="bg-vault">
        <div className="mx-auto flex max-w-6xl flex-wrap items-center gap-4 px-5 py-10">
          <LogoMark className="size-9" />
          <p className="text-vault-muted text-sm">jwallet · a learning build on Stripe&apos;s sandbox. No real money moves.</p>
          <nav className="text-vault-muted ml-auto flex gap-5 text-sm">
            <Link href="/wallet" className="hover:text-vault-foreground">
              Wallet
            </Link>
            <Link href="/dashboard" className="hover:text-vault-foreground">
              Merchants
            </Link>
            <Link href="/recon" className="hover:text-vault-foreground">
              Ops
            </Link>
          </nav>
        </div>
      </footer>
    </div>
  );
}

function DeskLabel({ icon: Icon, label, light = false }: { icon: typeof Wallet; label: string; light?: boolean }) {
  return (
    <span
      className={
        light
          ? "bg-vault text-gold inline-flex w-fit items-center gap-2 rounded-full px-3 py-1.5 text-xs font-semibold tracking-[0.12em] uppercase"
          : "text-gold inline-flex w-fit items-center gap-2 rounded-full border border-white/15 bg-white/5 px-3 py-1.5 text-xs font-semibold tracking-[0.12em] uppercase"
      }
    >
      <Icon className="size-4" /> {label}
    </span>
  );
}

// The wallet's balance card drawn small, with sample figures.
function MiniBalance() {
  return (
    <div className="bg-brand mt-8 w-64 rounded-2xl p-4 text-white shadow-2xl ring-1 ring-white/15" aria-hidden>
      <p className="text-xs text-white/70">Balance</p>
      <p className="tabular mt-1 text-3xl font-semibold tracking-tight">$1,284.60</p>
      <div className="mt-3 flex gap-1.5 text-[0.7rem]">
        <span className="rounded-full bg-white/15 px-2 py-0.5">USD</span>
        <span className="rounded-full bg-white/15 px-2 py-0.5">Test money</span>
      </div>
    </div>
  );
}

// The dashboard's order bars drawn small, with sample figures; paid orders in gold.
function MiniBars() {
  const bars = [32, 48, 40, 64, 52, 78, 60, 92, 70, 84, 66, 100];
  return (
    <div className="bg-muted/70 mt-8 rounded-2xl p-5" aria-hidden>
      <span className="text-muted-foreground text-xs">Collected</span>
      <p className="tabular mt-1 text-2xl font-semibold tracking-tight">$1,560.50</p>
      <div className="mt-4 flex h-20 items-end gap-1.5">
        {bars.map((h, i) => (
          <span key={i} className={i % 3 === 2 ? "bg-primary/25 flex-1 rounded-t" : "bg-gold flex-1 rounded-t"} style={{ height: `${h}%` }} />
        ))}
      </div>
    </div>
  );
}

function LedgerTicker() {
  const row = (copy: string) =>
    postings.map(([kind, debit, credit, amount]) => (
      <span key={`${copy}-${kind}`} className="flex shrink-0 items-center gap-3 px-6 font-mono text-[0.8rem]">
        <span className="text-gold">{kind}</span>
        <span className="text-vault-muted">DR {debit}</span>
        <span className="text-vault-muted">CR {credit}</span>
        <span className="tabular text-vault-foreground">{amount}</span>
        <span className="bg-gold/50 ml-3 size-1 rounded-full" />
      </span>
    ));
  return (
    <div className="border-t border-white/10 bg-black/15 py-4" role="img" aria-label="Sample ledger journals scrolling by">
      <div className="overflow-hidden [mask-image:linear-gradient(to_right,transparent,black_8%,black_92%,transparent)]">
        <div className="ticker flex w-max" aria-hidden>
          {row("a")}
          {row("b")}
        </div>
      </div>
    </div>
  );
}
