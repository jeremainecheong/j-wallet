import "server-only";
import type { EdgeRequest } from "@/lib/edge";
import { currentTeam, teamApi } from "@/lib/team/api";

// One request about the open business's customers.
export async function customersApi<T>(path: string, init?: EdgeRequest): Promise<T> {
  const { organisation, merchantId } = await currentTeam();
  return teamApi<T>(`/app/organisations/${organisation.id}/${path}${path.includes("?") ? "&" : "?"}merchant_id=${merchantId}`, init);
}
