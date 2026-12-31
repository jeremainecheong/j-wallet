import Link from "next/link";
import { ArrowRight } from "@/components/icons";
import { FollowSale } from "./FollowSale";
import { People } from "./People";
import { Across, Chain, Drawing, Honeycomb, Islands, Lanes, Rosette, Seals, Trip } from "./drawings";
import { Row } from "./Row";

// The machinery behind the app, a page for each part of it.
const PAGES = [
  { href: "/engineering", title: "Engineering marvels", text: "The map of every part, and what keeps it right, fast and open.", drawing: <Trip /> },
  { href: "/demo/engine", title: "The engine", text: "Up to 500 payments at once, four ways to make them go wrong.", drawing: <Rosette /> },
  { href: "/demo/thief", title: "The thief", text: "Steal $240, pass it on and see who notices.", drawing: <Chain /> },
  { href: "/demo/race", title: "The race", text: "The database against a ledger we built ourselves.", drawing: <Lanes /> },
  { href: "/demo/region", title: "The lost region", text: "Three regions keep the books. Pick one and switch it off.", drawing: <Islands /> },
  { href: "/books", title: "The sealed record", text: "Check a real payment on your own device.", drawing: <Seals /> },
  { href: "/demo/move", title: "The shop move", text: "The whole recording, there and back.", drawing: <Across /> },
  { href: "/demo/cells", title: "The three cells", text: "Break a third of jwallet. The rest does not notice.", drawing: <Honeycomb /> },
];

// Everything there is, for those who would rather look around by themselves.
export function More({ title }: { title: string }) {
  return (
    <section aria-labelledby="more" className="border-t border-white/12 pt-14 md:pt-20">
      <h2 id="more" className="font-display text-[1.75rem] leading-tight md:text-[2.15rem]">
        {title}
      </h2>
      <div className="mt-8 grid gap-x-16 gap-y-12 lg:grid-cols-2">
        <div>
          <h3 className="text-vault-muted pb-3">Be somebody in the app</h3>
          <ul className="border-t border-white/12">
            <People />
            <li className="border-b border-white/12">
              <FollowSale />
            </li>
          </ul>
        </div>
        <div>
          <h3 className="text-vault-muted pb-3">See how it is made</h3>
          <ul className="border-t border-white/12">
            {PAGES.map(({ href, title: name, text, drawing }) => (
              <li key={href} className="border-b border-white/12">
                <Link href={href} className={Row.box}>
                  <Drawing className={Row.picture}>{drawing}</Drawing>
                  <Row.Words title={name} text={text} />
                  <ArrowRight className={Row.arrow} />
                </Link>
              </li>
            ))}
          </ul>
        </div>
      </div>
      <p className="text-vault-muted mt-8">
        Building something? Buy on{" "}
        <Link href="/demo/website" className="text-vault-foreground underline underline-offset-4">
          a shop’s own website
        </Link>
        , or read{" "}
        <Link href="/docs" className="text-vault-foreground underline underline-offset-4">
          the docs
        </Link>
        .
      </p>
    </section>
  );
}

