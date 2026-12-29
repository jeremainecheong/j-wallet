import type { PushApi, PushSettings } from "@/lib/app/push";

type Answer = { data?: { key: string | null; on: boolean; show_details: boolean; preferences: PushSettings["preferences"] }; error?: { message: string } };

async function ask(method: string, body: Record<string, unknown>): Promise<PushSettings> {
  let answer: Answer;
  try {
    const response = await fetch("/dashboard/push", { method, headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
    answer = (await response.json()) as Answer;
  } catch {
    throw new Error("Could not reach jwallet. Check your connection and try again.");
  }
  if (answer.error) throw new Error(answer.error.message);
  const { key = null, on = false, show_details = false, preferences = [] } = answer.data ?? {};
  return { key, on, showDetails: show_details, preferences };
}

// Notifications for the signed-in member of a shop's team.
export const teamPush: PushApi = {
  audience: "team",
  status: (endpoint) => ask("POST", { endpoint }),
  turnOn: ({ showDetails, ...device }) => ask("PUT", { ...device, show_details: showDetails }),
  choose: (category, enabled, endpoint) => ask("PATCH", { category, enabled, endpoint }),
  turnOff: async (endpoint) => void (await ask("DELETE", { endpoint })),
};
