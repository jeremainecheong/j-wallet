import { answer, tillApi } from "@/lib/till/api";

// from and to are the shop's own midnight and the next one, which only its browser knows.
export async function GET(request: Request): Promise<Response> {
  const asked = new URL(request.url).searchParams;
  const range = new URLSearchParams({ from: asked.get("from") ?? "", to: asked.get("to") ?? "", register: asked.get("register") ?? "", location: asked.get("location") ?? "" });
  return answer(request, (merchantId) => tillApi(`/day?${range}`, merchantId));
}
