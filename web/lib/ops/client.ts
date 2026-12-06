// Server-side client for the read-only ops GraphQL API (jwallet-ops, served by
// edge_api at /ops/graphql). Only server components call it: the bearer token
// stays on the server and never reaches the browser.

export class OpsApiError extends Error {}

type GraphQLResponse<T> = { data?: T; errors?: { message: string }[] };

export async function opsQuery<T>(query: string, variables: Record<string, unknown> = {}): Promise<T> {
  const url = process.env.OPS_API_URL;
  const token = process.env.OPS_API_TOKEN;
  if (!url || !token) {
    throw new OpsApiError("OPS_API_URL and OPS_API_TOKEN are not set for the web server.");
  }

  let response: Response;
  try {
    response = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json", authorization: `Bearer ${token}` },
      body: JSON.stringify({ query, variables }),
      cache: "no-store",
      signal: AbortSignal.timeout(10_000),
    });
  } catch (error) {
    throw new OpsApiError(`The ops API at ${url} did not answer (${(error as Error).message}).`);
  }
  if (!response.ok) throw new OpsApiError(`The ops API answered HTTP ${response.status}.`);

  const body = (await response.json()) as GraphQLResponse<T>;
  if (body.errors?.length) throw new OpsApiError(body.errors.map((e) => e.message).join("; "));
  if (!body.data) throw new OpsApiError("The ops API returned no data.");
  return body.data;
}
