import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer, type IncomingMessage } from "node:http";
import type { AddressInfo } from "node:net";
import { after, before, beforeEach, describe, it } from "node:test";
import {
  APIError,
  AuthenticationError,
  ConflictError,
  ConnectionError,
  constructEvent,
  generateTestHeader,
  IdempotencyError,
  JWallet,
  JWalletError,
  NotFoundError,
  RateLimitError,
  SignatureVerificationError,
} from "../src/index.ts";

type Seen = { method: string; url: string; headers: IncomingMessage["headers"]; body: string };
type Reply = { status?: number; headers?: Record<string, string>; body?: unknown; hangUp?: boolean };

const seen: Seen[] = [];
let replies: Reply[] = [];
const server = createServer(async (req, res) => {
  let body = "";
  for await (const chunk of req) body += chunk;
  seen.push({ method: req.method!, url: req.url!, headers: req.headers, body });
  const reply = replies.length > 1 ? replies.shift()! : replies[0]!;
  if (reply.hangUp) return void req.socket.destroy();
  res.writeHead(reply.status ?? 200, { "content-type": "application/json", ...reply.headers });
  res.end(typeof reply.body === "string" ? reply.body : JSON.stringify(reply.body ?? {}));
});
let jwallet: JWallet;

before(async () => {
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  jwallet = new JWallet({ apiKey: "sk_test_1", baseUrl: `http://127.0.0.1:${(server.address() as AddressInfo).port}/` });
});
after(() => server.close());
beforeEach(() => {
  seen.length = 0;
  replies = [{}];
});

const failure = (status: number, code: string, type = "invalid_request_error"): Reply => ({
  status,
  headers: { "x-request-id": "req-1" },
  body: { error: { type, code, message: "no", param: "amount", request_id: "req-1" } },
});

describe("requests", () => {
  it("sends the key, version and JSON body", async () => {
    replies = [{ body: { id: "o1", object: "order" } }];
    const order = await jwallet.orders.create({ amount: 4200, currency: "usd" }, { idempotencyKey: "inv-1" });
    assert.equal(order.id, "o1");
    const [request] = seen;
    assert.equal(`${request!.method} ${request!.url}`, "POST /v1/orders");
    assert.deepEqual(JSON.parse(request!.body), { amount: 4200, currency: "usd" });
    assert.equal(request!.headers.authorization, "Bearer sk_test_1");
    assert.equal(request!.headers["jwallet-version"], "2026-12-06");
    assert.equal(request!.headers["idempotency-key"], "inv-1");
  });

  it("leaves undefined query values out and escapes ids", async () => {
    await jwallet.orders.list({ limit: 5, starting_after: undefined });
    await jwallet.orders.retrieve("a/b?c");
    assert.deepEqual(seen.map((r) => r.url), ["/v1/orders?limit=5", "/v1/orders/a%2Fb%3Fc"]);
    assert.throws(() => jwallet.orders.retrieve(""), TypeError);
  });

  it("needs an API key", () => {
    const saved = process.env.JWALLET_API_KEY;
    delete process.env.JWALLET_API_KEY;
    assert.throws(() => new JWallet(), JWalletError);
    if (saved) process.env.JWALLET_API_KEY = saved;
  });
});

describe("retries", () => {
  it("repeats a lost or refused POST with the same idempotency key", async () => {
    replies = [{ hangUp: true }, failure(503, "service_unavailable", "api_error"), { body: { id: "o1" } }];
    assert.equal((await jwallet.orders.create({ amount: 1, currency: "usd" })).id, "o1");
    assert.equal(seen.length, 3);
    assert.equal(new Set(seen.map((r) => r.headers["idempotency-key"])).size, 1);
    assert.match(String(seen[0]!.headers["idempotency-key"]), /^[0-9a-f-]{36}$/);
  });

  it("does not repeat a request the API refused", async () => {
    replies = [failure(409, "order_not_payable")];
    await assert.rejects(jwallet.orders.capture("o1"), ConflictError);
    assert.equal(seen.length, 1);
  });

  it("waits as long as Retry-After asks, then gives up with the error", async () => {
    const impatient = new JWallet({ apiKey: "k", baseUrl: `http://127.0.0.1:${(server.address() as AddressInfo).port}`, maxRetries: 1 });
    replies = [{ ...failure(429, "rate_limit", "rate_limit_error"), headers: { "retry-after": "1" } }];
    const started = Date.now();
    await assert.rejects(impatient.balance.retrieve(), RateLimitError);
    assert.ok(Date.now() - started >= 990);
    assert.equal(seen.length, 2);
  });

  it("reports the idempotency key when no answer ever comes", async () => {
    const offline = new JWallet({ apiKey: "k", baseUrl: "http://127.0.0.1:1", maxRetries: 0 });
    await assert.rejects(
      offline.orders.create({ amount: 1, currency: "usd" }, { idempotencyKey: "inv-9" }),
      (error) => error instanceof ConnectionError && error.idempotencyKey === "inv-9",
    );
  });

  it("stops when the caller aborts", async () => {
    replies = [{ hangUp: true }];
    const reason = new Error("stopped");
    await assert.rejects(jwallet.balance.retrieve({}, { signal: AbortSignal.abort(reason) }), (error) => error === reason);
  });
});

describe("errors", () => {
  it("maps each kind and keeps the details", async () => {
    const cases: [Reply, new (...args: never[]) => APIError][] = [
      [failure(401, "api_key_invalid", "authentication_error"), AuthenticationError],
      [failure(404, "resource_missing"), NotFoundError],
      [failure(400, "idempotency_key_reused", "idempotency_error"), IdempotencyError],
    ];
    for (const [reply, kind] of cases) {
      replies = [reply];
      await assert.rejects(jwallet.orders.retrieve("x"), (error) => {
        assert.ok(error instanceof kind);
        assert.deepEqual([error.param, error.requestId], ["amount", "req-1"]);
        return true;
      });
    }
  });

  it("copes with an answer that is not JSON", async () => {
    replies = [{ status: 404, body: "<html>" }];
    await assert.rejects(jwallet.orders.retrieve("x"), (error) => error instanceof NotFoundError && error.code === "http_404");
  });
});

describe("pages", () => {
  it("walks every page", async () => {
    replies = [
      { body: { data: [{ id: "a" }, { id: "b" }], has_more: true } },
      { body: { data: [{ id: "c" }], has_more: false } },
    ];
    const ids: string[] = [];
    for await (const order of jwallet.orders.listAll({ limit: 2 })) ids.push(order.id);
    assert.deepEqual(ids, ["a", "b", "c"]);
    assert.deepEqual(seen.map((r) => r.url), ["/v1/orders?limit=2", "/v1/orders?limit=2&starting_after=b"]);
  });
});

describe("webhooks", () => {
  const vectors = JSON.parse(readFileSync(new URL("../../testdata/webhook_signatures.json", import.meta.url), "utf8"));
  for (const { name, body, header, now, valid } of vectors.cases) {
    it(`${valid ? "accepts" : "refuses"} ${name}`, () => {
      const check = () => constructEvent(body, header, vectors.secret, { now });
      if (valid) assert.equal(check().type, "order.completed");
      else assert.throws(check, SignatureVerificationError);
      if (valid) assert.equal(constructEvent(Buffer.from(body), header, ["old", vectors.secret], { now }).object, "event");
    });
  }

  it("signs test bodies, and never accepts an empty secret", () => {
    const body = '{"type":"order.created"}';
    assert.equal(constructEvent(body, generateTestHeader(body, "s"), "s").type, "order.created");
    assert.throws(() => constructEvent(body, generateTestHeader(body, "s"), ""), SignatureVerificationError);
  });
});

describe("the API description", () => {
  const spec = JSON.parse(readFileSync(new URL("../../../web/public/openapi.json", import.meta.url), "utf8"));

  it("has a method here for every operation", () => {
    const camel = (name: string) => name.replace(/_(\w)/g, (_, letter: string) => letter.toUpperCase());
    for (const item of Object.values<Record<string, { "x-sdk": { resource: string; method: string } }>>(spec.paths)) {
      for (const { "x-sdk": call } of Object.values(item)) {
        const resource = jwallet[camel(call.resource) as "orders"] as unknown as Record<string, unknown>;
        assert.equal(typeof resource?.[camel(call.method)], "function", `${call.resource}.${call.method}`);
      }
    }
  });
});
