import { demoEnabled } from "@/lib/demo/config";
import { demoAnswer } from "@/lib/demo/server";

// Whether the order a visitor is following has been paid, and its number in the books.
export async function GET(_: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  if (!demoEnabled || !/^[0-9a-f-]{36}$/.test(id)) return new Response(null, { status: 404 });
  try {
    const { status, body } = await demoAnswer(`/sales/${id}`, { method: "GET" });
    return Response.json(body, { status, headers: { "cache-control": "no-store" } });
  } catch (error) {
    console.error(error);
    return Response.json({ error: "unavailable" }, { status: 503 });
  }
}
