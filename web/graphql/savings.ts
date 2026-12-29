// Savings pots and round-ups (edge_api Wallet.savings and Wallet.pot).
import type { Money } from "@/lib/money";
import type { UserError } from "./checkout";
import { SCHEDULE_FIELDS, type Schedule } from "./schedules";
import type { Wallet } from "./wallet";

const MONEY = "{ amountMinor currency }";

export type Pot = {
  id: string;
  name: string;
  balance: Money;
  goal: Money | null;
  // A calendar day, such as "2027-05-01".
  targetOn: string | null;
  goalReached: boolean;
  closed: boolean;
  createdAt: string;
};

export type RoundUps = { potId: string; multiple: number; waiting: Money; purchases: number };
export type Savings = { pots: Pot[]; total: Money; roundUps: RoundUps | null };

const POT = `id name balance ${MONEY} goal ${MONEY} targetOn goalReached closed createdAt`;

// Pots, round-ups and planned payments: everything the wallet keeps for later, in one request.
export const SAVINGS_QUERY = `
  query Savings($currency: String) {
    viewer { id wallet(currency: $currency) { id savings {
      pots { ${POT} } total ${MONEY} roundUps { potId multiple waiting ${MONEY} purchases }
    } schedules { ${SCHEDULE_FIELDS} } } }
  }
`;
export type SavingsData = { viewer: { id: string; wallet: { id: string; savings: Savings; schedules: Schedule[] } } | null };

export type PotMoveKind = "BY_HAND" | "ROUND_UP" | "SCHEDULED" | "CLOSING";
// One change of a pot's balance. amount is signed: positive went in.
export type PotMove = { id: string; kind: PotMoveKind; amount: Money; purchases: number | null; createdAt: string };
export type PotMovePage = { entries: PotMove[]; nextCursor: string | null };

export const POT_MOVES_QUERY = `
  query PotMoves($id: ID!, $first: Int, $after: String) {
    viewer { id wallet { id pot(id: $id) { id moves(first: $first, after: $after) {
      entries { id kind amount ${MONEY} purchases createdAt } nextCursor
    } } } }
  }
`;
export type PotMovesVariables = { id: string; first: number; after: string | null };
export type PotMovesData = { viewer: { id: string; wallet: { id: string; pot: { id: string; moves: PotMovePage } | null } } | null };

const AFTER = `wallet { id currency available ${MONEY} } errors { code message }`;
export type SavingsAnswer = { wallet: Wallet | null; errors: UserError[] };

export type PotTerms = { name: string; goalMinor?: string; targetOn?: string };

export const CREATE_POT_MUTATION = `
  mutation CreatePot($input: CreatePotInput!) { answer: createPot(input: $input) { pot { id } ${AFTER} } }
`;
export const UPDATE_POT_MUTATION = `
  mutation UpdatePot($input: UpdatePotInput!) { answer: updatePot(input: $input) { pot { id } ${AFTER} } }
`;
export const MOVE_POT_MONEY_MUTATION = `
  mutation MovePotMoney($input: MovePotMoneyInput!) { answer: movePotMoney(input: $input) { ${AFTER} } }
`;
export const CLOSE_POT_MUTATION = `
  mutation ClosePot($input: ClosePotInput!) { answer: closePot(input: $input) { ${AFTER} } }
`;
export const SET_ROUND_UPS_MUTATION = `
  mutation SetRoundUps($input: SetRoundUpsInput!) { answer: setRoundUps(input: $input) { ${AFTER} } }
`;
export const TURN_OFF_ROUND_UPS_MUTATION = `
  mutation TurnOffRoundUps { answer: turnOffRoundUps(input: {}) { ${AFTER} } }
`;
export const MOVE_ROUND_UPS_MUTATION = `
  mutation MoveRoundUps($input: MoveRoundUpsInput!) { answer: moveRoundUps(input: $input) { ${AFTER} } }
`;
export type AnswerData<Extra = object> = { answer: SavingsAnswer & Extra };
