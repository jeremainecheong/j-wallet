import { publicBooks } from "@/lib/books/server";

// The sealed record for anybody to check: this site's own pages, web/public/check-receipt.py, and whoever keeps a copy.
export const GET = () => publicBooks("/books", "public, max-age=5");
