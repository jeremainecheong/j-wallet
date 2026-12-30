import "server-only";
import { ApiError, edgeRequest } from "@/lib/edge";
import type { BooksRecord } from "./record";

export async function publicBooks(path: string, cacheControl: string): Promise<Response> {
  try {
    return Response.json(await edgeRequest(path), { headers: { "cache-control": cacheControl, "access-control-allow-origin": "*" } });
  } catch (error) {
    const status = error instanceof ApiError ? error.status : 503;
    return Response.json({ error: { message: status === 404 ? "There is no such record." : "Try again in a minute." } }, { status });
  }
}

// null: jwallet does not answer, or keeps no record here yet.
export const readBooks = () => edgeRequest<BooksRecord>("/books").catch(() => null);
