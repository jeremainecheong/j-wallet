"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useRef } from "react";
import { Coin } from "@/components/brand/Coin";
import { ShopMark } from "@/components/brand/ShopMark";
import { AlertCircle, ArrowRight, Loader2, Search } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { findCustomers, useCustomerSearch } from "@/lib/ops/customerSearch";
import { customerPath, kindLabel, nameOf, whyFound, type CustomerMatch } from "@/lib/ops/customers";

const EXAMPLES = [
  ["An email address", "Or just the start of it. The address on a receipt works too."],
  ["A person's name", "First, last or both, each written out in full."],
  ["A shop's name", "Any three letters of it or more."],
  ["A number", "The shop's own order number, or any number of ours or Stripe's."],
];

export function CustomerSearch() {
  const { text, busy, result, error, signedOut } = useCustomerSearch();
  const input = useRef<HTMLInputElement>(null);
  const router = useRouter();
  useEffect(() => {
    if (signedOut) router.push("/ops/sign-in");
  }, [signedOut, router]);
  // Typed in the quick menu, or before going to a customer and back.
  useEffect(() => {
    if (input.current && text) input.current.value = text;
  }, [text]);

  return (
    <>
      <form
        role="search"
        className="flex flex-wrap items-end gap-3"
        onSubmit={(event) => {
          event.preventDefault();
          void findCustomers(input.current?.value ?? "");
        }}
      >
        <div className="grid min-w-0 flex-1 basis-72 gap-2">
          <Label htmlFor="customer-search">Email, name, shop or order</Label>
          <Input ref={input} id="customer-search" type="search" autoFocus autoComplete="off" autoCapitalize="none" spellCheck={false} maxLength={200} enterKeyHint="search" className="h-14 px-5 md:text-[1.05rem] [&::-webkit-search-cancel-button]:hidden" />
        </div>
        <Button type="submit" size="xl" className="max-sm:w-full" aria-disabled={busy}>
          {busy ? <Loader2 className="animate-spin" /> : <Search />} Search
        </Button>
      </form>

      <p role="status" className="sr-only">
        {busy ? "Searching" : result ? `${result.matches.length} found` : ""}
      </p>
      {error && (
        <Alert variant="destructive">
          <AlertCircle />
          <AlertTitle>{error}</AlertTitle>
        </Alert>
      )}
      {result && result.matches.length > 0 && <Matches matches={result.matches} more={result.more} />}
      {result && result.matches.length === 0 && <Nobody text={text} />}
      {!result && !error && !busy && <WhatToType />}
    </>
  );
}

function Matches({ matches, more }: { matches: CustomerMatch[]; more: boolean }) {
  return (
    <section aria-label="Customers found" className="space-y-3">
      <ul className="divide-y border-y">
        {matches.map((match) => (
          <li key={match.kind + match.id} className="hover:bg-accent/40 group relative flex items-center gap-4 px-0.5 py-3 transition-colors">
            {match.kind === "merchant" ? <ShopMark name={nameOf(match)} className="big-text:hidden" /> : <Coin name={nameOf(match)} className="big-text:hidden" />}
            <div className="min-w-0 flex-1">
              <Link
                href={customerPath(match.kind, match.id)}
                className="focus-visible:after:ring-ring/60 font-medium break-words outline-none after:absolute after:inset-0 focus-visible:after:ring-[3px] focus-visible:after:ring-inset"
              >
                {nameOf(match)}
              </Link>
              {match.name && match.email && <p className="text-muted-foreground text-sm break-words">{match.email}</p>}
              {whyFound(match) && <p className="text-muted-foreground text-sm">{whyFound(match)}</p>}
            </div>
            <div className="flex shrink-0 flex-wrap items-center justify-end gap-2 big-text:shrink">
              {match.stopped && <Badge variant="destructive">Stopped</Badge>}
              <Badge variant="outline">{kindLabel(match)}</Badge>
              <ArrowRight className="text-muted-foreground size-4 transition-transform group-hover:translate-x-0.5 max-sm:hidden motion-reduce:transition-none" aria-hidden />
            </div>
          </li>
        ))}
      </ul>
      {more && <p className="text-muted-foreground text-sm">There are more. Type more of the name, or the whole address, to narrow it down.</p>}
    </section>
  );
}

function Nobody({ text }: { text: string }) {
  return (
    <div className="border-y py-9">
      <h2 className="font-display text-[1.75rem] leading-[0.95] break-words md:text-[2.1rem]">Nobody matches “{text}”</h2>
      <p className="text-muted-foreground mt-2.5 max-w-md text-pretty">
        Names have to be written out in full. Check the spelling, or ask for the email address or the number on their receipt.
      </p>
    </div>
  );
}

function WhatToType() {
  return (
    <section aria-label="What you can type">
      <dl className="grid gap-x-10 gap-y-6 sm:grid-cols-2">
        {EXAMPLES.map(([what, how]) => (
          <div key={what} className="border-t pt-4 text-sm">
            <dt className="font-medium">{what}</dt>
            <dd className="text-muted-foreground mt-1">{how}</dd>
          </div>
        ))}
      </dl>
      <p className="text-muted-foreground mt-8 text-xs">Every search and every customer you open is recorded under your name.</p>
    </section>
  );
}
