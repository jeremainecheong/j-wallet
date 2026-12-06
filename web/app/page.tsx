import Link from "next/link";
import { ArrowRight, BookOpen, Gavel, LayoutDashboard, Scale, ShoppingCart, Wallet } from "@/components/icons";
import { SiteHeader } from "@/components/shell/SiteHeader";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Card, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";

const areas = [
  {
    title: "Buyers",
    items: [
      { href: "/wallet", label: "Wallet", icon: Wallet, body: "Balance, sandbox top-ups and sending money to other buyers." },
      { href: "/dashboard", label: "Checkout", icon: ShoppingCart, body: "Pay an order with your wallet or a card. Merchants create the link." },
    ],
  },
  {
    title: "Merchants",
    items: [{ href: "/dashboard", label: "Dashboard", icon: LayoutDashboard, body: "Orders, checkout links, capture, refunds and webhooks." }],
  },
  {
    title: "Operations",
    items: [
      { href: "/recon", label: "Reconciliation", icon: Scale, body: "Where our ledger and Stripe disagree, by age and owner." },
      { href: "/disputes", label: "Disputes", icon: Gavel, body: "Chargebacks by evidence deadline, with money movements." },
      { href: "/ledger", label: "Ledger lookup", icon: BookOpen, body: "Every journal and posting for a payment, order or wallet." },
    ],
  },
];

export default function Home() {
  return (
    <div className="flex min-h-dvh flex-col">
      <SiteHeader />
      <main className="mx-auto w-full max-w-5xl flex-1 px-4 py-16">
        <section className="space-y-5">
          <Badge variant="outline">Stripe sandbox · no real money</Badge>
          <h1 className="max-w-2xl text-4xl font-semibold tracking-tight text-balance sm:text-5xl">
            Marketplace payments with a wallet built in.
          </h1>
          <p className="text-muted-foreground max-w-2xl text-lg text-pretty">
            Buyers pay from a stored balance or a card. Merchants get orders, captures, refunds and signed webhooks. Every cent
            lands in a double-entry ledger that reconciles against Stripe.
          </p>
          <div className="flex flex-wrap gap-3">
            <Button asChild size="lg">
              <Link href="/wallet">
                Open your wallet <ArrowRight />
              </Link>
            </Button>
            <Button asChild size="lg" variant="outline">
              <Link href="/dashboard">Merchant dashboard</Link>
            </Button>
          </div>
        </section>

        <div className="mt-16 space-y-10">
          {areas.map((area) => (
            <section key={area.title} className="space-y-4">
              <h2 className="text-muted-foreground text-sm font-medium tracking-wide uppercase">{area.title}</h2>
              <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
                {area.items.map((item) => (
                  <Link key={item.label} href={item.href} className="group focus-visible:outline-none">
                    <Card className="group-hover:border-primary/40 group-focus-visible:ring-ring/50 h-full transition-colors group-focus-visible:ring-[3px]">
                      <CardHeader>
                        <div className="bg-primary/10 text-primary mb-2 grid size-9 place-items-center rounded-lg">
                          <item.icon className="size-5" />
                        </div>
                        <CardTitle className="flex items-center gap-1">
                          {item.label}
                          <ArrowRight className="size-4 opacity-0 transition-all group-hover:translate-x-0.5 group-hover:opacity-100" />
                        </CardTitle>
                        <CardDescription>{item.body}</CardDescription>
                      </CardHeader>
                    </Card>
                  </Link>
                ))}
              </div>
            </section>
          ))}
        </div>
      </main>
      <footer className="text-muted-foreground border-t py-6 text-center text-xs">J-Wallet · a learning build on Stripe&apos;s sandbox</footer>
    </div>
  );
}
