import { answerBankStep } from "@/lib/bankStep";

// The buyer's answer to the bank step, for payments on the Stripe fake only.
export async function POST(request: Request): Promise<Response> {
  const body = await request.json().catch(() => null);
  return new Response(null, { status: await answerBankStep(body) });
}
