// The demo service's control API (ruby/demo). Only this server can reach it.
import "server-only";
import { demoEnabled } from "./config";

export const demoPost = <T>(path: string, body: Record<string, unknown> = {}): Promise<T> => demo(path, { method: "POST", body: JSON.stringify(body) });

export const demoGet = <T>(path: string): Promise<T> => demo(path, { method: "GET" });

async function demo<T>(path: string, request: RequestInit): Promise<T> {
  const base = process.env.DEMO_API_URL;
  if (!demoEnabled || !base) throw new Error("this deployment has no demo");
  const response = await fetch(`${base}${path}`, {
    ...request,
    headers: { "content-type": "application/json" },
    cache: "no-store",
    signal: AbortSignal.timeout(10_000),
  });
  if (!response.ok) throw new Error(`the demo answered ${response.status}`);
  return (await response.json()) as T;
}
