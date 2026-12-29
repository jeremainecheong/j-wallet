import { answer, tillApi } from "@/lib/till/api";

export async function POST(request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  return answer(request, (merchantId) => tillApi(`/sales/${encodeURIComponent(id)}/cancel`, merchantId, { method: "POST" }));
}
