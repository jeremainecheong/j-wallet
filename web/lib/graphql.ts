// A small GraphQL client for edge_api. The browser calls /graphql on this
// origin; next.config.ts rewrites it to edge_api so no CORS is involved.
import { readBuyerToken } from "./buyerSession";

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
  const token = readBuyerToken();
  let response: Response;
  try {
    response = await fetch("/graphql", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Accept: "application/graphql-response+json, application/json",
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: JSON.stringify({ query, variables: variables ?? {} }),
      signal,
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === "AbortError") throw error;
    throw new GraphQLRequestError("Could not reach J-Wallet. Check your connection and try again.", "NETWORK");
  }

  let body: { data?: TData | null; errors?: GraphQLErrorBody[] };
  try {
    body = await response.json();
  } catch {
    throw new GraphQLRequestError(`J-Wallet answered ${response.status}.`, "UNAVAILABLE");
  }
  const first = body.errors?.[0];
  if (first) throw new GraphQLRequestError(first.message, first.extensions?.code ?? "INTERNAL");
  if (!body.data) throw new GraphQLRequestError("Empty response from J-Wallet.", "INTERNAL");
  return body.data;
}
