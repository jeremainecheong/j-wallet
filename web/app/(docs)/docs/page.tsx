import Link from "next/link";
import { Samples } from "@/components/docs/Code";
import { A, DocTitle, H2, Next, P } from "@/components/docs/prose";
import { ArrowRight } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { FIRST_ORDER } from "@/lib/docs/guides";
import { tags } from "@/lib/docs/spec";

export default function DocsHome() {
  return (
    <>
      <div className="grid items-start gap-x-12 gap-y-6 xl:grid-cols-2">
        <div>
          <DocTitle title="Take payments with jwallet">
            Create an order, send your buyer to its checkout page, and hear from us when it is paid.
          </DocTitle>
          <div className="-mt-4 flex flex-wrap gap-3">
            <Button asChild size="lg">
              <Link href="/docs/quickstart">
                Take your first payment <ArrowRight />
              </Link>
            </Button>
            <Button asChild size="lg" variant="outline">
              <Link href="/docs/api/orders">API reference</Link>
            </Button>
          </div>
        </div>
        <Samples samples={FIRST_ORDER} label="Create an order in" />
      </div>

      <H2 id="how-it-fits-together">How a payment goes</H2>
      <ol className="my-6 grid gap-x-8 gap-y-6 border-t pt-6 sm:grid-cols-2 xl:grid-cols-4">
        {[
          ["Your server", "Creates an order for the amount and gets a checkout_url back."],
          ["Your buyer", "Pays there with their balance, a card, or both."],
          ["jwallet", "Sends your server order.completed, signed, and the buyer back to your return_url."],
          ["You", "Ship. The money joins your balance and goes out with your payouts."],
        ].map(([who, what]) => (
          <li key={who}>
            <p className="font-semibold">{who}</p>
            <p className="text-muted-foreground mt-1 text-sm leading-6 text-pretty">{what}</p>
          </li>
        ))}
      </ol>
      <P>
        This is a sandbox: every card is a <A href="/docs/testing">test card</A> and no real money moves.
      </P>

      <H2>What the API covers</H2>
      <div className="my-4 divide-y border-y">
        {tags.map((tag) => (
          <Link key={tag.slug} href={`/docs/api/${tag.slug}`} className="hover:bg-accent grid gap-x-8 gap-y-1 px-2 py-4 transition-colors md:grid-cols-[12rem_1fr]">
            <span className="font-medium">{tag.name}</span>
            <span className="text-muted-foreground text-sm leading-6 text-pretty">{tag.description}</span>
          </Link>
        ))}
      </div>

      <Next
        links={[
          { href: "/docs/quickstart", title: "Quickstart", text: "From nothing to a paid order." },
          { href: "/docs/webhooks", title: "Webhooks", text: "Know the moment an order is paid." },
        ]}
      />
    </>
  );
}
