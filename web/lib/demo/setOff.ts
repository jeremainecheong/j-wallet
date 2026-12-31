// Pays the order of a trip across the map (/engineering) the way checkout does: as Ines, through edge_api, in a trace that
// every service on the way reports its part of.
import "server-only";
import { context, propagation, ROOT_CONTEXT, SpanStatusCode, trace } from "@opentelemetry/api";
import { VERIFY_SIGN_IN_MUTATION } from "@/graphql/auth";
import { APPROVE_ORDER_MUTATION, type ApproveOrderData } from "@/graphql/checkout";
import { buyerApi } from "@/lib/buyer/api";
import { demoPost } from "./server";
import type { Way } from "./trip";

export type Ticket = { id: string; order_id: string; traceparent: string; amount: number };

// Visa's test card, as anybody may use it. Nothing about a saved card has to be looked up first.
const CARD = "pm_card_visa";
const TRIES = 4;
// A session works far longer than this. Everybody's payments share one, so that Ines's list of devices stays short.
const KEEP = 10 * 60 * 1000;

let session: { token: string; until: number } | null = null;
let signingIn: Promise<string> | null = null;

async function signIn(headers: Headers): Promise<string> {
  // A code stops working when somebody else comes in as Ines a moment before, so take another.
  for (let tries = 1; tries <= TRIES; tries++) {
    const door = await demoPost<{ sign_in_id: string; code: string }>("/enter/buyer");
    const variables = { input: { signInId: door.sign_in_id, code: door.code } };
    const answer = await buyerApi(JSON.stringify({ query: VERIFY_SIGN_IN_MUTATION, variables }), { session: null, headers });
    const token = answer.headers.get("x-buyer-session");
    if (token) {
      session = { token, until: Date.now() + KEEP };
      return token;
    }
    await new Promise((resolve) => setTimeout(resolve, Math.random() * 300 * tries));
  }
  throw new Error("nobody could sign in as Ines");
}

const asInes = (headers: Headers): Promise<string> => {
  if (session && session.until > Date.now()) return Promise.resolve(session.token);
  signingIn ??= signIn(headers).finally(() => (signingIn = null));
  return signingIn;
};

/** Sends the payment off and says whether it was taken on. A card is charged after this has answered. */
export async function setOff(ticket: Ticket, way: Way, headers: Headers): Promise<boolean> {
  const pay = async () => {
    const token = await asInes(headers);
    const variables = {
      input: {
        orderId: ticket.order_id,
        idempotencyKey: ticket.id,
        expectedMinor: String(ticket.amount),
        ...(way === "card" ? { fundingKind: "CARD", stripePaymentMethodId: CARD } : { fundingKind: "WALLET" }),
      },
    };
    const parent = propagation.extract(ROOT_CONTEXT, { traceparent: ticket.traceparent });
    return context.with(parent, () =>
      trace.getTracer("jwallet").startActiveSpan("press pay", async (span) => {
        try {
          const answer = await buyerApi(JSON.stringify({ query: APPROVE_ORDER_MUTATION, variables }), { session: token, headers });
          const { data, errors } = (await answer.json()) as { data?: ApproveOrderData; errors?: { extensions?: { code?: string } }[] };
          const no = errors?.[0]?.extensions?.code ?? data?.approveOrder.errors[0]?.code;
          if (no) span.setStatus({ code: SpanStatusCode.ERROR, message: no });
          return no ?? null;
        } finally {
          span.end();
        }
      }),
    );
  };
  let no = await pay();
  // The world started over, and the old session with it.
  if (no === "UNAUTHENTICATED") {
    session = null;
    no = await pay();
  }
  if (no) console.error(`the map's payment was refused: ${no}`);
  return no === null;
}
