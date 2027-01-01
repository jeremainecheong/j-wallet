"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useOptimistic, useRef, useState, useTransition } from "react";
import { Loader2, Search } from "@/components/icons";
import { FILTER } from "@/components/merchant/filter";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { customersUrl, GROUP_TAB, GROUPS, sumGroups, type Groups, type View } from "@/lib/merchant/customers";

export function CustomerFilters({ view, groups, contacts }: { view: View; groups: Groups; contacts: boolean }) {
  const router = useRouter();
  const [words, setWords] = useState(view.q);
  const [asked, setAsked] = useState(view.q);
  const [busy, start] = useTransition();
  // Lights up as it is pressed, and the list follows.
  const [lit, light] = useOptimistic(view.group);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const go = (next: View) => {
    clearTimeout(timer.current);
    setAsked(next.q);
    start(() => router.replace(customersUrl(next), { scroll: false }));
  };
  useEffect(() => () => clearTimeout(timer.current), []);

  // The list can also change from outside: Customers in the menu shows everyone again, and the box says so too.
  const [listed, setListed] = useState(view.q);
  if (view.q !== listed) {
    setListed(view.q);
    if (view.q !== asked) {
      setAsked(view.q);
      setWords(view.q);
    }
  }

  return (
    <div className="flex flex-col gap-3 lg:flex-row lg:items-center lg:justify-between">
      <nav aria-label="Groups" className="-mx-4 flex gap-2 overflow-x-auto px-4 py-1 [scrollbar-width:none] md:mx-0 md:px-0">
        {[null, ...GROUPS].map((group) => (
          <Link
            key={group ?? "all"}
            href={customersUrl({ ...view, q: words, group })}
            scroll={false}
            onNavigate={() => {
              clearTimeout(timer.current);
              start(() => light(group));
            }}
            aria-current={lit === group ? "true" : undefined}
            className={FILTER}
          >
            {group ? GROUP_TAB[group] : "Everyone"}
            <span className="tabular font-normal">{sumGroups(groups, "count", group ?? "all").toLocaleString("en-US")}</span>
          </Link>
        ))}
      </nav>
      <div className="flex gap-2">
        <div className="relative min-w-0 flex-1 lg:w-64">
          {busy ? (
            <Loader2 className="text-muted-foreground pointer-events-none absolute top-3.5 left-4 size-4.5 animate-spin" aria-hidden />
          ) : (
            <Search className="text-muted-foreground pointer-events-none absolute top-1/2 left-4 size-4.5 -translate-y-1/2" aria-hidden />
          )}
          <Input
            type="search"
            value={words}
            maxLength={100}
            onChange={(event) => {
              const box = event.target;
              const q = box.value;
              setWords(q);
              clearTimeout(timer.current);
              timer.current = setTimeout(() => box.value === q && go({ ...view, q: q.trim() }), 250);
            }}
            placeholder={contacts ? "Name, email or code" : "Code"}
            aria-label="Search customers"
            className="bg-card h-11 rounded-full pr-4 pl-11"
          />
        </div>
        <Select value={view.sort} onValueChange={(sort) => go({ ...view, q: words.trim(), sort: sort as View["sort"] })}>
          <SelectTrigger aria-label="Sort by" className="h-11! rounded-full px-4 text-sm!">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="recent">Last visit</SelectItem>
            <SelectItem value="spent">Most spent</SelectItem>
            <SelectItem value="visits">Most visits</SelectItem>
          </SelectContent>
        </Select>
      </div>
    </div>
  );
}
