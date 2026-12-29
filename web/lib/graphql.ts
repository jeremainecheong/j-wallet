// A small GraphQL client for edge_api. The browser calls /graphql on this
// origin; app/graphql/route.ts adds the session cookie and passes it on.
import { signedInMark } from "./buyerSession";
import { requestBody, takeEarly } from "./earlyFetch";

export type GraphQLErrorBody = { message: string; extensions?: { code?: string } };

export class GraphQLRequestError extends Error {
  constructor(
    message: string,
    readonly code: string,
  ) {
    super(message);
    this.name = "GraphQLRequestError";
  }
}

export async function graphql<TData, TVariables extends Record<string, unknown> = Record<string, never>>(
  query: string,
  variables?: TVariables,
  { signal }: { signal?: AbortSignal } = {},
): Promise<TData> {
  const requested = requestBody({ query, variables });
  let response: Response;
  try {
    // An early answer that failed on the way is simply asked for again.
    const early = await takeEarly(requested, signedInMark())?.catch(() => null);
    if (signal?.aborted) throw new DOMException("Aborted", "AbortError");
    response = early ?? (await fetch("/graphql", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/graphql-response+json, application/json",
      },
      body: requested,
      signal,
    }));
  } catch (error) {
    if (error instanceof DOMException && error.name === "AbortError") throw error;
    throw new GraphQLRequestError("Could not reach jwallet. Check your connection and try again.", "NETWORK");
  }

  let body: { data?: TData | null; errors?: GraphQLErrorBody[] };
  try {
    body = await response.json();
  } catch {
    throw new GraphQLRequestError("jwallet is having trouble right now. Try again in a moment.", "UNAVAILABLE");
  }
  const first = body.errors?.[0];
  if (first) throw new GraphQLRequestError(first.message, first.extensions?.code ?? "INTERNAL");
  if (!body.data) throw new GraphQLRequestError("Empty response from jwallet.", "INTERNAL");
  return body.data;
}
