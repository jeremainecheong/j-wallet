import { ANSWER_SHOP_MESSAGES_MUTATION, type AnswerShopMessagesData } from "@/graphql/shops";
import { buyerApi } from "@/lib/buyer/api";
import { errorLine } from "@/lib/serverLog";

// The unsubscribe button inside a mail app (RFC 8058). The mail provider's server presses it, so there is no session, no
// page of ours and no origin to check: knowing the code is the permission, and all it can do is stop messages.
export async function POST(request: Request, { params }: { params: Promise<{ code: string }> }): Promise<Response> {
  const { code } = await params;
  const done = (status: number) => new Response(null, { status, headers: { "cache-control": "no-store" } });
  try {
    const body = JSON.stringify({ query: ANSWER_SHOP_MESSAGES_MUTATION, variables: { input: { code, messages: false } } });
    const answer = await buyerApi(body, { session: null, headers: request.headers });
    const { data } = (await answer.json()) as { data?: AnswerShopMessagesData | null };
    if (!data) return done(503);
    const failed = data.answerShopMessages.errors[0];
    // A code nobody has is not worth another try.
    return done(!failed ? 200 : failed.code === "NOT_FOUND" ? 404 : 503);
  } catch (error) {
    console.error(errorLine("stop_messages_failed", error));
    return done(503);
  }
}
