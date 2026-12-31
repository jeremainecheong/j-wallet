import Image from "next/image";
import Link from "next/link";
import { Lockup } from "@/components/shell/Logo";
import { demoEnabled } from "@/lib/demo/config";
import { Actions } from "./Actions";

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
    links: [
      ["Help centre", "/help"],
      ["Contact us", "/help/contact"],
      ["Status", "/status"],
      ["The sealed record", "/books"],
      ...(demoEnabled ? ([["Engineering", "/engineering"]] as const) : []),
    ],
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

// Closing band and footer of the public pages: the vault door, falling into the links.
export function PublicFooter() {
  return (
    <footer className="relative isolate overflow-hidden bg-[#0b0d0d] text-white">
      <Image src="/art/money-vault.webp" alt="" fill sizes="100vw" className="-z-10 object-cover object-[78%_center] opacity-60 md:opacity-100" />
      <div className="absolute inset-x-0 bottom-0 -z-10 h-[45%] bg-gradient-to-t from-[#0b0d0d] from-40% to-transparent" />
      <div className="reveal mx-auto max-w-6xl px-5 pt-28 pb-44 md:pt-36 md:pb-56">
        <h2 className="font-display text-[2.5rem] leading-[1.06] text-balance md:text-[4.1rem]">
          Free to start.
          <br />
          Look around first.
        </h2>
        <p className="mt-5 max-w-md text-lg text-pretty text-white/75">Step behind the counter of a shop, or into a regular&apos;s wallet. Nothing to fill in.</p>
        <Actions dark className="mt-9" />
      </div>

      <div className="mx-auto grid max-w-6xl gap-10 px-5 pb-28 md:grid-cols-[1fr_auto] md:pb-12">
        <div>
          <Lockup className="text-[1.7rem]" />
          <p className="mt-4 max-w-xs text-sm text-pretty text-white/65">jwallet is a demo. The shops in it are invented and no real money moves.</p>
        </div>
        <nav className="grid grid-cols-2 gap-10 text-sm sm:grid-cols-4 sm:gap-12" aria-label="Footer">
          {COLUMNS.map((column) => (
            <div key={column.title}>
              <p className="font-semibold">{column.title}</p>
              <ul className="mt-3 space-y-2">
                {column.links.map(([label, href]) => (
                  <li key={href}>
                    <Link href={href} className="text-white/65 hover:text-white">
                      {label}
                    </Link>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </nav>
        <p className="text-xs text-white/50 md:col-span-2">© 2026 jwallet</p>
      </div>
    </footer>
  );
}
