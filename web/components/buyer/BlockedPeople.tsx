"use client";

import { useEffect, useState } from "react";
import { toast } from "sonner";
import { Coin } from "@/components/brand/Coin";
import { Button } from "@/components/ui/button";
import { BLOCKED_QUERY, UNBLOCK_MUTATION, type BlockedData, type BlockedPerson, type UnblockData } from "@/graphql/requests";
import { graphql } from "@/lib/graphql";

// People whose money requests the buyer never sees. Shows nothing until there is someone.
export function BlockedPeople() {
  const [people, setPeople] = useState<BlockedPerson[]>([]);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const controller = new AbortController();
    graphql<BlockedData>(BLOCKED_QUERY, undefined, { signal: controller.signal })
      .then(({ viewer }) => setPeople(viewer?.blockedRequesters ?? []))
      .catch(() => {}); // the rest of the account page does not depend on it
    return () => controller.abort();
  }, []);

  async function unblock({ id, email }: BlockedPerson) {
    setBusy(true);
    try {
      const variables = { input: { requesterId: id } };
      const { unblockRequester: result } = await graphql<UnblockData, typeof variables>(UNBLOCK_MUTATION, variables);
      if (!result.blockedRequesters) return void toast.error(result.errors[0]?.message ?? "Could not unblock them. Try again.");
      setPeople(result.blockedRequesters);
      toast.success(`${email} can ask you for money again`);
    } catch {
      toast.error("Could not reach jwallet. Check your connection and try again.");
    } finally {
      setBusy(false);
    }
  }

  if (people.length === 0) return null;
  return (
    <section className="space-y-2.5" aria-labelledby="blocked-people">
      <h2 id="blocked-people" className="text-muted-foreground pl-4 text-xs font-semibold tracking-[0.12em] uppercase">
        Blocked people
      </h2>
      <ul className="surface divide-y px-4" data-testid="blocked">
        {people.map((person) => (
          <li key={person.id} className="flex items-center gap-3 py-3">
            <Coin name={person.email} className="size-9 text-sm" />
            <span className="min-w-0 flex-1 truncate text-sm font-medium">{person.email}</span>
            <Button variant="outline" size="sm" disabled={busy} onClick={() => void unblock(person)}>
              Unblock
            </Button>
          </li>
        ))}
      </ul>
    </section>
  );
}
