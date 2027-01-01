import { Fragment } from "react";
import Link from "next/link";
import { slugify } from "@/lib/docs/slug";
import { cn } from "@/lib/utils";

// The docs' text styles. Lines stay under about 70 characters; code and tables may be wider.

export function DocTitle({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <header className="mb-12 max-w-[45rem] space-y-5">
      <h1 className="font-display text-[2.75rem] leading-[0.93] text-balance md:text-[3.5rem]">{title}</h1>
      <p className="text-muted-foreground text-lg text-pretty md:text-xl">{children}</p>
    </header>
  );
}

export function H2({ children, id }: { children: string; id?: string }) {
  const anchor = id ?? slugify(children);
  return (
    <h2 id={anchor} className="group font-display mt-18 mb-4 scroll-mt-24 text-[1.75rem] leading-[1.02] first:mt-0">
      <a href={`#${anchor}`} className="decoration-foreground/30 underline-offset-4 hover:underline">
        {children}
      </a>
    </h2>
  );
}

export function P({ children, className }: { children: React.ReactNode; className?: string }) {
  return <p className={cn("my-4 max-w-[45rem] leading-7 text-pretty", className)}>{children}</p>;
}

// A long name in code may go on in the next line, but only where a word in it ends: subscription.|created, charge|Declined.
const words = (name: string) =>
  name.split(/(?<=[._/])|(?<=[a-z])(?=[A-Z])/).map((word, i) => (
    <Fragment key={i}>
      {i > 0 && <wbr />}
      {word}
    </Fragment>
  ));

export function Ic({ children }: { children: React.ReactNode }) {
  return (
    <code className="bg-muted rounded-md px-1.5 py-0.5 font-mono text-[0.85em] wrap-break-word">
      {typeof children === "string" && children.length > 12 ? words(children) : children}
    </code>
  );
}

export function A({ href, children }: { href: string; children: React.ReactNode }) {
  return (
    <Link href={href} className="decoration-foreground/40 hover:decoration-foreground font-medium underline underline-offset-4">
      {children}
    </Link>
  );
}

export function List({ children }: { children: React.ReactNode }) {
  return <ul className="marker:text-muted-foreground my-4 max-w-[45rem] list-disc space-y-2 pl-5 leading-7">{children}</ul>;
}

/** Numbered steps, joined by a line. */
export function Steps({ children }: { children: React.ReactNode }) {
  return <ol className="space-y-14 [counter-reset:step]">{children}</ol>;
}

export function Step({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <li className="relative pl-12 [counter-increment:step] md:pl-16">
      <span
        aria-hidden
        className="bg-primary text-primary-foreground tabular absolute top-0 left-0 grid size-8 place-items-center rounded-full text-sm font-semibold before:content-[counter(step)]"
      />
      <h2 id={slugify(title)} className="scroll-mt-24 text-xl leading-8 font-semibold tracking-tight">
        {title}
      </h2>
      <div className="mt-2 [&>figure]:my-5 [&>div]:my-5">{children}</div>
    </li>
  );
}

// On a phone, two columns share the width; with more, the last one goes under the others.
export function Table({ head, rows }: { head: string[]; rows: React.ReactNode[][] }) {
  const stacked = head.length > 2;
  return (
    <div className="focus-visible:ring-ring/50 my-6 overflow-x-auto rounded-lg outline-none focus-visible:ring-[3px]" tabIndex={0} role="region" aria-label={head.join(", ")}>
      <table className={cn("w-full text-left text-sm", stacked && "max-md:block")}>
        <thead className={stacked ? "max-md:sr-only" : undefined}>
          <tr className="text-muted-foreground border-b">
            {head.map((cell) => (
              <th key={cell} scope="col" className="py-3 pr-6 font-medium last:pr-0">
                {cell}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className={stacked ? "max-md:block" : undefined}>
          {rows.map((row, i) => (
            <tr key={i} className={cn("border-b align-top last:border-0", stacked && "max-md:flex max-md:flex-wrap max-md:gap-x-4 max-md:gap-y-1 max-md:py-3.5")}>
              {row.map((cell, j) => (
                <td key={j} className={cn("py-3 pr-6 leading-6 text-pretty last:pr-0", stacked && "max-md:p-0 max-md:last:basis-full", stacked && j > 0 && "max-md:not-last:flex-1 max-md:not-last:basis-[55%]")}>
                  {cell}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/** Something that costs money or time when missed. Use it rarely. */
export function Note({ children }: { children: React.ReactNode }) {
  return <p className="bg-vault my-6 max-w-[45rem] rounded-[0.875rem] px-5 py-4 leading-7 font-medium text-pretty">{children}</p>;
}

/** Where to go from here. */
export function Next({ links }: { links: { href: string; title: string; text: string }[] }) {
  return (
    <nav aria-label="Next" className="mt-20 grid gap-4 sm:grid-cols-2">
      {links.map((link) => (
        <Link key={link.href} href={link.href} className="bg-vault pressable group block rounded-[1.25rem] p-6">
          <span className="text-lg font-semibold tracking-tight underline-offset-4 group-hover:underline">{link.title}</span>
          <span className="text-muted-foreground mt-1 block text-pretty">{link.text}</span>
        </Link>
      ))}
    </nav>
  );
}
