import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, test } from "node:test";
import { generateTestHeader, JWallet } from "jwallet";
import { createShop } from "../src/shop.ts";
import { Store } from "../src/store.ts";

const SECRET = "whsec_test";
const calls: { url: string; key: string | undefined; body: Record<string, unknown> }[] = [];
const store = new Store(":memory:");
let api: Server, shop: Server, base: string;

const listen = (server: Server) =>
  new Promise<string>((done) => server.listen(0, "127.0.0.1", () => done(`http://127.0.0.1:${(server.address() as AddressInfo).port}`)));

before(async () => {
  // Stands in for J-Wallet: answers every POST with an order-shaped object.
  api = createServer(async (req, res) => {
    let raw = "";
    for await (const chunk of req) raw += chunk;
    calls.push({ url: req.url!, key: req.headers["idempotency-key"] as string, body: JSON.parse(raw) });
    const id = `order-${calls.length}`;
    res.setHeader("content-type", "application/json");
    if ((JSON.parse(raw) as { reason?: string }).reason && refuse) {
      res.statusCode = 409;
      return res.end(JSON.stringify({ error: { type: "invalid_request_error", code: "payment_disputed", message: "no" } }));
    }
    res.end(JSON.stringify({ id, checkout_url: `https://pay.example/${id}` }));
  });
  const jwallet = new JWallet({ apiKey: "sk_test_x", baseUrl: await listen(api), maxRetries: 0 });
  shop = createShop({ jwallet, store, webhookSecret: () => SECRET, baseUrl: "http://localhost:4242" });
  base = await listen(shop);
});
after(() => (api.close(), shop.close()));

let refuse = false;
const post = (path: string, body: string, headers: Record<string, string> = { "content-type": "application/x-www-form-urlencoded" }) =>
  fetch(base + path, { method: "POST", body, headers, redirect: "manual" });
const hook = (event: object, secret = SECRET) => {
  const body = JSON.stringify(event);
  return post("/webhooks", body, { "jwallet-signature": generateTestHeader(body, secret) });
};

async function buy() {
  const answer = await post("/buy", "product=rose-window&price=1");
  const sale = store.sales()[0]!;
  return { answer, sale };
}
const completed = (sale: string, id = `evt-${sale}`) => ({ id, type: "order.completed", data: { order: { merchant_reference: sale } } });

test("buying creates an order at the catalogue price and goes to checkout", async () => {
  const { answer, sale } = await buy();
  assert.equal(answer.status, 303);
  assert.equal(answer.headers.get("location"), `https://pay.example/${sale.jwallet_order}`);
  const { key, body } = calls.at(-1)!;
  assert.equal(key, sale.id);
  assert.deepEqual(body, {
    amount: 5600,
    currency: "usd",
    merchant_reference: sale.id,
    return_url: `http://localhost:4242/thanks?sale=${sale.id}`,
  });
});

test("only a signed webhook marks a sale as paid", async () => {
  const { sale } = await buy();
  const thanks = async () => (await fetch(`${base}/thanks?sale=${sale.id}`)).text();
  assert.match(await thanks(), /Confirming your payment/);
  assert.equal((await hook(completed(sale.id), "wrong")).status, 400);
  assert.equal(store.sale(sale.id)!.status, "waiting");
  assert.equal((await hook(completed(sale.id))).status, 200);
  assert.match(await thanks(), /Thank you/);
});

test("a webhook delivered twice counts once, and unknown events are accepted", async () => {
  const { sale } = await buy();
  let ran = 0;
  assert.equal(store.once("evt-x", () => ran++), true);
  assert.equal(store.once("evt-x", () => ran++), false);
  assert.equal(ran, 1);
  await hook(completed(sale.id));
  assert.equal((await hook(completed(sale.id))).status, 200);
  assert.equal((await hook({ id: "evt-y", type: "payout.paid", data: {} })).status, 200);
});

test("a refund follows its webhook, and a refused one leaves the sale paid", async () => {
  const { sale } = await buy();
  await hook(completed(sale.id));
  refuse = true;
  await post("/refund", `sale=${sale.id}`);
  assert.equal(store.sale(sale.id)!.status, "paid");
  refuse = false;
  await post("/refund", `sale=${sale.id}`);
  await post("/refund", `sale=${sale.id}`);
  assert.equal(calls.filter((c) => c.key === `refund-${sale.id}`).length, 2); // the refused one and one more
  assert.equal(store.sale(sale.id)!.status, "refunding");
  await hook({ id: "evt-r", type: "refund.succeeded", data: { order_id: sale.jwallet_order } });
  assert.equal(store.sale(sale.id)!.status, "refunded");
});
