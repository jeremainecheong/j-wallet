import Image from "next/image";
import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { demoEnabled } from "@/lib/demo/config";
import { Actions } from "./Actions";
import { Foot } from "./Foot";

const COLUMNS = [
  {
    title: "For shops",
    links: [
      ["Pricing", "/pricing"],
      ["Open your shop", "/sign-up"],
      ["Sign in", "/sign-in"],
      ["Docs", "/docs"],
    ],
  },
  {
    title: "For customers",
    links: [
      ["Your wallet", "/wallet"],
      ["Activity", "/wallet?view=activity"],
      ["Cards", "/wallet?view=cards"],
    ],
  },
  {
    title: "Help",
    links: [["Help centre", "/help"], ["Contact us", "/help/contact"], ["Status", "/status"], ["The sealed record", "/books"], ...(demoEnabled ? ([["Engineering", "/engineering"]] as const) : [])],
  },
  {
    title: "The small print",
    links: [
      ["Terms", "/terms"],
      ["Privacy", "/privacy"],
      ["Security", "/security"],
    ],
  },
] as const;

// The way in once more, then the links. Under every page. picture: a shop's front above it, for the homepage.
export function PublicFooter({ picture = false }: { picture?: boolean }) {
  return (
    <footer className="bg-muted text-foreground">
      {picture && (
        <Image
          src="/art/photos/shopfront.webp"
          width={2048}
          height={1152}
          sizes="(min-width: 48rem) 100vw, 178vw"
          alt="A shop painted sage green, with plants and pottery in its window. The sign over the window says Your shop."
          className="reveal h-[26rem] w-full object-cover object-[30%_0%] md:h-[min(56vw,46rem)] md:object-[50%_20%]"
        />
      )}
      <div className="mx-auto w-full max-w-6xl px-5">
        <div className="flex flex-col gap-8 py-16 md:flex-row md:items-end md:justify-between md:py-24">
          <div>
            <h2 className="font-display text-[2.15rem] leading-[0.97] md:text-[2.9rem]">
              Free to start.
              <br />
              Look around first.
            </h2>
            <p className="text-muted-foreground mt-4 max-w-sm text-[1.05rem] text-pretty">Step behind the counter of a shop, or into a regular&apos;s wallet. Nothing to fill in.</p>
          </div>
          <Actions />
        </div>

        <div className="grid gap-12 border-t pt-12 pb-10 md:grid-cols-[1fr_auto] md:pb-4">
          <div>
            <Lockup className="text-(--logo) text-[1.5rem]" />
            <p className="text-muted-foreground mt-4 max-w-xs text-sm text-pretty">jwallet is a demo. The shops in it are invented and no real money moves.</p>
            <p className="text-muted-foreground mt-4 text-sm">© 2027 jwallet</p>
          </div>
          <nav className="grid grid-cols-2 gap-x-10 gap-y-9 text-sm sm:grid-cols-4 sm:gap-x-14" aria-label="Footer">
            {COLUMNS.map((column) => (
              <div key={column.title}>
                <p className="font-medium">{column.title}</p>
                <ul className="mt-2">
                  {column.links.map(([label, href]) => (
                    <li key={href}>
                      <Link href={href} className="text-muted-foreground hover:text-foreground flex min-h-9 items-center transition-colors duration-150">
                        {label}
                      </Link>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </nav>
        </div>
      </div>
      <Foot />
    </footer>
  );
}
