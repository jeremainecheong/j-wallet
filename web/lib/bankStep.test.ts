import { afterEach, describe, expect, it, vi } from "vitest";
import { answerBankStep } from "./bankStep";

const secret = "pi_1_secret_fake";
const reply = (status: number, body: object = {}) => new Response(JSON.stringify(body), { status });
const found = () => reply(200, { client_secret: secret });

afterEach(() => vi.unstubAllEnvs());

describe("answerBankStep", () => {
  it("passes the answer on for the right payment", async () => {
    const send = vi.fn().mockResolvedValueOnce(found()).mockResolvedValueOnce(reply(200));
    expect(await answerBankStep({ clientSecret: secret, decision: "decline" }, send)).toBe(204);
    const [url, init] = send.mock.calls[1];
    expect(String(url)).toBe("http://localhost:12111/_fake/payment_intents/pi_1/authenticate");
    expect(init.body).toBe('{"outcome":"fail"}');
  });

  it("refuses a wrong secret and malformed input", async () => {
    const send = vi.fn().mockResolvedValue(found());
    expect(await answerBankStep({ clientSecret: "pi_1_secret_guess", decision: "approve" }, send)).toBe(404);
    expect(send).toHaveBeenCalledTimes(1);
    for (const body of [null, {}, { clientSecret: "pi_1/../x_secret_a", decision: "approve" }, { clientSecret: secret, decision: "maybe" }]) {
      expect(await answerBankStep(body, send)).toBe(400);
    }
  });

  it("says when the payment stopped waiting, or nobody answered", async () => {
    const late = vi.fn().mockResolvedValueOnce(found()).mockResolvedValueOnce(reply(400));
    expect(await answerBankStep({ clientSecret: secret, decision: "approve" }, late)).toBe(409);
    const down = vi.fn().mockRejectedValue(new TypeError("refused"));
    expect(await answerBankStep({ clientSecret: secret, decision: "approve" }, down)).toBe(502);
  });

  it("never calls Stripe", async () => {
    vi.stubEnv("STRIPE_API_BASE", "https://api.stripe.com");
    const send = vi.fn();
    expect(await answerBankStep({ clientSecret: secret, decision: "approve" }, send)).toBe(404);
    expect(send).not.toHaveBeenCalled();
  });
});
