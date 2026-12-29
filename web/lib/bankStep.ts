// Passes a buyer's answer to the bank step on to the Stripe fake, which plays
// the bank. Stripe itself is never called from here: with real Stripe the
// buyer's browser talks to it directly, through Stripe.js.
const apiBase = () => process.env.STRIPE_API_BASE ?? "http://localhost:12111";

// The HTTP status to answer with.
export async function answerBankStep(body: unknown, send: typeof fetch = fetch): Promise<number> {
  const { clientSecret, decision } = (body ?? {}) as Record<string, unknown>;
  const intent = typeof clientSecret === "string" ? /^(pi_[A-Za-z0-9]+)_secret_[A-Za-z0-9]+$/.exec(clientSecret)?.[1] : null;
  if (!intent || (decision !== "approve" && decision !== "decline")) return 400;

  const base = new URL(apiBase());
  if (base.hostname === "stripe.com" || base.hostname.endsWith(".stripe.com")) return 404;
  const controls = new URL("/_fake/", base);
  try {
    const found = await send(new URL(`objects/payment_intent/${intent}`, controls), { cache: "no-store" });
    if (!found.ok) return found.status === 404 ? 404 : 502;
    // Knowing the secret is what makes this the buyer's own payment.
    if ((await found.json()).client_secret !== clientSecret) return 404;
    const answered = await send(new URL(`payment_intents/${intent}/authenticate`, controls), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ outcome: decision === "approve" ? "succeed" : "fail" }),
    });
    if (answered.ok) return 204;
    return answered.status === 400 ? 409 : 502;
  } catch {
    return 502;
  }
}
