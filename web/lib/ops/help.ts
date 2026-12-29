// Support's inbox. The shape is ruby/edge_api/app/lib/help_json.rb's.
import type { Conversation, HelpMessage, HelpState } from "@/lib/help/topics";
import type { CustomerKind } from "./customers";

export type StaffMessage = HelpMessage & { internal: boolean; staff_name: string };
export type StaffConversation = Omit<Conversation, "messages"> & {
  id: string;
  /** Since when it is in this state. */
  since: string;
  email: string;
  name: string;
  address_confirmed: boolean;
  messages: StaffMessage[];
  customers: { kind: CustomerKind; id: string; name: string }[];
};
export type Inbox = { requests: StaffConversation[]; next: string | null; open_count: number };

export const VIEWS: { state: HelpState; label: string; empty: string }[] = [
  { state: "OPEN", label: "Waiting for us", empty: "Nobody is waiting for an answer." },
  { state: "ANSWERED", label: "Answered", empty: "Nothing is waiting for a customer." },
  { state: "CLOSED", label: "Closed", empty: "Nothing has been closed yet." },
];
export const viewOf = (value: unknown) => VIEWS.find((view) => view.state === value) ?? VIEWS[0];
