import "server-only";
import { connection } from "next/server";
import { cache } from "react";
import { edgeRequest } from "@/lib/edge";
import type { Status } from "@/lib/status";

// status is null when jwallet does not answer at all, which is an answer too.
// now is when we asked: how old the answer is counts from there.
export const readStatus = cache(async (): Promise<{ status: Status | null; now: number }> => {
  await connection();
  const status = await edgeRequest<Status>("/status").catch(() => null);
  return { status, now: Date.now() };
});
