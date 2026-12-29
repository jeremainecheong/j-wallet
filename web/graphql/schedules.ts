// Planned payments (edge_api Wallet.schedules). They are read together with the pots, in SAVINGS_QUERY.
import type { Money } from "@/lib/money";
import type { UserError } from "./checkout";

export type Every = "ONCE" | "WEEK" | "FORTNIGHT" | "MONTH";

export type Schedule = {
  id: string;
  amount: Money;
  note: string | null;
  every: Every;
  // Calendar days, such as "2027-05-01".
  firstOn: string;
  nextOn: string | null;
  untilOn: string | null;
  paused: boolean;
  misses: number;
  // Why the last try did not work.
  missedWhy: string | null;
  // The person it goes to, or the pot.
  toEmail: string | null;
  toBuyerId: string | null;
  potId: string | null;
  potName: string | null;
};

export const SCHEDULE_FIELDS = "id amount { amountMinor currency } note every firstOn nextOn untilOn paused misses missedWhy toEmail toBuyerId potId potName";

export type SchedulePlan = {
  amountMinor: string;
  every: Every;
  firstOn: string;
  timeZone: string;
  note?: string;
  toEmail?: string;
  toBuyerId?: string;
  potId?: string;
};
type Answer = { schedule: { id: string } | null; errors: UserError[] };
export type ScheduleAnswer = { answer: Answer };

export const CREATE_SCHEDULE_MUTATION = `
  mutation CreateSchedule($input: CreateScheduleInput!) { answer: createSchedule(input: $input) { schedule { id } errors { code message } } }
`;
export const UPDATE_SCHEDULE_MUTATION = `
  mutation UpdateSchedule($input: UpdateScheduleInput!) { answer: updateSchedule(input: $input) { schedule { id } errors { code message } } }
`;
export type ScheduleChange = "PAUSE" | "RESUME" | "SKIP" | "STOP";
export const CHANGE_SCHEDULE_MUTATION = `
  mutation ChangeSchedule($input: ChangeScheduleInput!) { answer: changeSchedule(input: $input) { schedule { id } errors { code message } } }
`;
