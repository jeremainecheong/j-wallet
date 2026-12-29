import { edgeApiUrl } from "@/lib/edge";

// A product's picture, passed on from jwallet's API. It never changes, so browsers and caches keep it for good.
export async function GET(_request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  if (!/^[\da-f-]{36}$/.test(id)) return new Response(null, { status: 404 });
  const photo = await fetch(`${edgeApiUrl()}/photos/${id}`, { signal: AbortSignal.timeout(10_000) }).catch(() => null);
  if (!photo?.ok) return new Response(null, { status: photo?.status === 404 ? 404 : 503 });
  return new Response(photo.body, {
    headers: { "content-type": photo.headers.get("content-type") ?? "image/webp", "cache-control": "public, max-age=31536000, immutable" },
  });
}
