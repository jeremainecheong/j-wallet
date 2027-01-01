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

const TITLE = "font-display text-[1.9rem] leading-[1.02] text-balance md:text-[2.5rem]";

// Everything there is, for those who would rather look around by themselves.
export function More({ title }: { title: string }) {
  return (
    <>
      <section aria-labelledby="people">
        <h2 id="people" className={TITLE}>
          {title}
        </h2>
        <div className="mt-6 md:mt-8">
          <People />
        </div>
      </section>
      <section aria-labelledby="made" className="mt-16 md:mt-24">
        <h2 id="made" className={TITLE}>
          See how it is made
        </h2>
        <ul className="mt-6 grid gap-x-16 md:mt-8 lg:grid-cols-2">
          <li className="border-t">
            <FollowSale />
          </li>
          {PAGES.map(({ href, title: name, text, drawing }) => (
            <li key={href} className="border-t">
              <Link href={href} className={Row.box}>
                <Drawing className={Row.picture}>{drawing}</Drawing>
                <Row.Words title={name} text={text} />
                <ArrowRight className={Row.arrow} />
              </Link>
            </li>
          ))}
        </ul>
        <p className="text-muted-foreground mt-8 border-t pt-6">
          Building something? Buy on{" "}
          <Link href="/demo/website" className="text-foreground underline underline-offset-4">
            a shop’s own website
          </Link>
          , or read{" "}
          <Link href="/docs" className="text-foreground underline underline-offset-4">
            the docs
          </Link>
          .
        </p>
      </section>
    </>
  );
}
