"use client";

import { useCallback, useEffect, useState } from "react";
import { IDENTITY_QUERY, type BuyerIdentity, type IdentityData } from "@/graphql/identity";
import { GraphQLRequestError, graphql } from "@/lib/graphql";

export type IdentityState =
  | { kind: "loading" }
  | { kind: "signedOut" }
  | { kind: "failed"; message: string }
  | { kind: "ready"; buyerId: string; identity: BuyerIdentity };

// The signed-in buyer's KYC tier and limits. reload() fetches again;
// replace() takes a fresh identity from a mutation without a round trip.
export function useBuyerIdentity() {
  const [state, setState] = useState<IdentityState>({ kind: "loading" });
  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<IdentityData>(IDENTITY_QUERY, undefined, {
      signal: controller.signal,
    })
      .then(({ viewer }) =>
        setState(viewer ? { kind: "ready", buyerId: viewer.id, identity: viewer.identity } : { kind: "signedOut" }),
      )
      .catch((error: unknown) => {
        if (controller.signal.aborted) return;
        if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED")
          return setState({ kind: "signedOut" });
        setState({
          kind: "failed",
          message: error instanceof Error ? error.message : "Something went wrong.",
        });
      });
    return () => controller.abort();
  }, [version]);

  const replace = useCallback(
    (identity: BuyerIdentity) => setState((s) => (s.kind === "ready" ? { ...s, identity } : s)),
    [],
  );

  return { state, reload, replace };
}
