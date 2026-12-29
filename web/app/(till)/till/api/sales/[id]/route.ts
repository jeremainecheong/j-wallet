import { answer, tillApi } from "@/lib/till/api";

export async function GET(request: Request, { params }: { params: Promise<{ id: string }> }): Promise<Response> {
  const { id } = await params;
  return answer(request, (merchantId) => tillApi(`/sales/${encodeURIComponent(id)}`, merchantId));
}
