# J-Wallet for TypeScript

For Node 20 and later. No dependencies. Use it on your server only: your API key
must never reach a browser.

```ts
import { JWallet } from "jwallet";

const jwallet = new JWallet(); // reads JWALLET_API_KEY

const order = await jwallet.orders.create(
  { amount: 4200, currency: "usd", merchant_reference: "order-1001", return_url: "https://shop.example/thanks" },
  { idempotencyKey: "order-1001" },
);
// Send the buyer to order.checkout_url.
```

Amounts are in the smallest unit of the currency, so 4200 is $42.00.

## Webhooks

Pass the raw body, before anything parses it:

```ts
import { constructEvent, SignatureVerificationError } from "jwallet";

app.post("/webhooks", express.raw({ type: "application/json" }), (req, res) => {
  try {
    const event = constructEvent(req.body, req.header("JWallet-Signature"), process.env.JWALLET_WEBHOOK_SECRET!);
    if (event.type === "order.completed") fulfil(event.data.order);
    res.sendStatus(200);
  } catch (error) {
    if (!(error instanceof SignatureVerificationError)) throw error;
    res.sendStatus(400);
  }
});
```

`generateTestHeader(body, secret)` signs a body for your own tests.

## Lists

```ts
const page = await jwallet.orders.list({ limit: 20 });
for await (const order of jwallet.orders.listAll()) console.log(order.id);
```

## Errors

```ts
try {
  await jwallet.orders.capture(id);
} catch (error) {
  if (error instanceof APIError) console.log(error.code, error.param, error.requestId);
  if (error instanceof ConnectionError) retryLaterWith(error.idempotencyKey);
}
```

`AuthenticationError`, `InvalidRequestError`, `NotFoundError`, `ConflictError`,
`IdempotencyError` and `RateLimitError` are all `APIError`s.

## Options

`new JWallet({ apiKey, baseUrl, apiVersion, maxRetries, timeout })`. The base URL
defaults to `JWALLET_BASE_URL`, then to the local sandbox at
`http://localhost:3001`. `timeout` is in milliseconds.
