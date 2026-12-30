import type { NextRequest } from "next/server";
import { publicBooks } from "@/lib/books/server";

// The hashes that show a smaller record inside a larger one. The answer for two sizes never changes.
export const GET = (request: NextRequest) => {
  const asked = new URLSearchParams();
  for (const name of ["origin", "earlier", "size"]) asked.set(name, request.nextUrl.searchParams.get(name) ?? "");
  return publicBooks(`/books/proof?${asked}`, "public, max-age=86400, immutable");
};
