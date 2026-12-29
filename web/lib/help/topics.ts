// What a question is about. The values are HelpDesk::TOPICS in ruby/core/packs/help_desk.
export const TOPICS = [
  { value: "payment", label: "A payment or refund" },
  { value: "wallet", label: "Money in my wallet" },
  { value: "sign_in", label: "Signing in" },
  { value: "shop", label: "My shop" },
  { value: "privacy", label: "My personal data" },
  { value: "other", label: "Something else" },
] as const;

export const topicLabel = (value: string) => TOPICS.find((topic) => topic.value === value)?.label ?? "Something else";

export type HelpMessage = { id: string; author: "CUSTOMER" | "STAFF"; body: string; at: string };
export type HelpState = "OPEN" | "ANSWERED" | "CLOSED";
/** What the person who asked sees. */
export type Conversation = { reference: string; topic: string; state: HelpState; created_at: string; messages: HelpMessage[] };

export const MAX_BODY = 4000;
