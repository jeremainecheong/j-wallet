// Hand-written samples for the guides. The reference's are generated (samples.ts).
import type { Samples } from "./samples";

export const INSTALL: Partial<Samples> = {
  curl: `# Nothing to install.
export JWALLET_API_KEY=sk_test_your_key`,
  typescript: `# From your project, with the repository checked out beside it
npm install ../j-wallet/sdks/typescript
export JWALLET_API_KEY=sk_test_your_key`,
  python: `# From your project, with the repository checked out beside it
pip install ../j-wallet/sdks/python
export JWALLET_API_KEY=sk_test_your_key`,
  ruby: `# In your Gemfile, with the repository checked out beside your project
gem "jwallet", path: "../j-wallet/sdks/ruby"`,
};

export const FIRST_ORDER: Samples = {
  curl: `curl http://localhost:3001/v1/orders \\
  -H "Authorization: Bearer $JWALLET_API_KEY" \\
  -H "Idempotency-Key: order-1001" \\
  --json '{
    "amount": 4200,
    "currency": "usd",
    "merchant_reference": "order-1001",
    "return_url": "http://localhost:4242/thanks"
  }'`,
  typescript: `import { JWallet } from "jwallet";

const jwallet = new JWallet(); // reads JWALLET_API_KEY

const order = await jwallet.orders.create(
  {
    amount: 4200, // $42.00
    currency: "usd",
    merchant_reference: "order-1001",
    return_url: "http://localhost:4242/thanks",
  },
  { idempotencyKey: "order-1001" },
);

console.log(order.checkout_url);`,
  python: `from jwallet import JWallet

jwallet = JWallet()  # reads JWALLET_API_KEY

order = jwallet.orders.create(
    amount=4200,  # $42.00
    currency="usd",
    merchant_reference="order-1001",
    return_url="http://localhost:4242/thanks",
    idempotency_key="order-1001",
)

print(order["checkout_url"])`,
  ruby: `require "jwallet"

jwallet = JWallet::Client.new # reads JWALLET_API_KEY

order = jwallet.orders.create(
  amount: 4200, # $42.00
  currency: "usd",
  merchant_reference: "order-1001",
  return_url: "http://localhost:4242/thanks",
  idempotency_key: "order-1001"
)

puts order.checkout_url`,
};

export const HANDLER: Partial<Samples> = {
  typescript: `import { constructEvent, SignatureVerificationError } from "jwallet";

// Express. express.raw keeps the body exactly as it arrived.
app.post("/webhooks", express.raw({ type: "application/json" }), async (req, res) => {
  let event;
  try {
    event = constructEvent(req.body, req.headers["jwallet-signature"], process.env.JWALLET_WEBHOOK_SECRET!);
  } catch (error) {
    if (error instanceof SignatureVerificationError) return res.sendStatus(400);
    throw error;
  }

  if (event.type === "order.completed" && (await firstTime(event.id))) {
    await ship(event.data.order.merchant_reference);
  }
  res.sendStatus(200);
});`,
  python: `from jwallet import SignatureVerificationError, webhooks

# Flask. get_data() is the body exactly as it arrived.
@app.post("/webhooks")
def receive():
    try:
        event = webhooks.construct_event(
            request.get_data(), request.headers.get("JWallet-Signature"), WEBHOOK_SECRET
        )
    except SignatureVerificationError:
        return "", 400

    if event["type"] == "order.completed" and first_time(event["id"]):
        ship(event["data"]["order"]["merchant_reference"])
    return "", 200`,
  ruby: `# Rails. raw_post is the body exactly as it arrived.
class WebhooksController < ActionController::API
  def create
    event = JWallet::Webhook.construct_event(
      request.raw_post, request.headers["JWallet-Signature"], ENV.fetch("JWALLET_WEBHOOK_SECRET")
    )
    if event.type == "order.completed" && first_time?(event.id)
      ship(event.data.order.merchant_reference)
    end
    head :ok
  rescue JWallet::SignatureVerificationError
    head :bad_request
  end
end`,
};

export const TEST_HEADER: Partial<Samples> = {
  typescript: `import { generateTestHeader } from "jwallet";

const body = JSON.stringify({ id: "evt_1", type: "order.completed", data: { order } });
await fetch("http://localhost:4242/webhooks", {
  method: "POST",
  body,
  headers: { "JWallet-Signature": generateTestHeader(body, secret) },
});`,
  python: `import json
from jwallet import webhooks

body = json.dumps({"id": "evt_1", "type": "order.completed", "data": {"order": order}})
client.post(
    "/webhooks", data=body, headers={"JWallet-Signature": webhooks.generate_test_header(body, secret)}
)`,
  ruby: `body = JSON.generate(id: "evt_1", type: "order.completed", data: { order: })
post "/webhooks", params: body,
     headers: { "JWallet-Signature" => JWallet::Webhook.generate_test_header(body, secret) }`,
};

export const LIST_ALL: Samples = {
  curl: `curl "http://localhost:3001/v1/orders?limit=100&starting_after=$LAST_ID" \\
  -H "Authorization: Bearer $JWALLET_API_KEY"`,
  typescript: `for await (const order of jwallet.orders.listAll()) {
  console.log(order.id, order.status);
}`,
  python: `for order in jwallet.orders.list_all():
    print(order["id"], order["status"])`,
  ruby: `jwallet.orders.list_all.each do |order|
  puts "#{order.id} #{order.status}"
end`,
};

export const CATCH_ERRORS: Partial<Samples> = {
  typescript: `import { APIError, ConnectionError } from "jwallet";

try {
  await jwallet.orders.capture(orderId);
} catch (error) {
  if (error instanceof ConnectionError) {
    // No answer. It may have worked: try again with this key.
    await retryLater(orderId, error.idempotencyKey);
  } else if (error instanceof APIError) {
    console.error(error.code, error.param, error.requestId);
  } else {
    throw error;
  }
}`,
  python: `from jwallet import APIError, ConnectionError

try:
    jwallet.orders.capture(order_id)
except ConnectionError as error:
    # No answer. It may have worked: try again with this key.
    retry_later(order_id, error.idempotency_key)
except APIError as error:
    print(error.code, error.param, error.request_id)`,
  ruby: `begin
  jwallet.orders.capture(order_id)
rescue JWallet::ConnectionError => e
  # No answer. It may have worked: try again with this key.
  retry_later(order_id, e.idempotency_key)
rescue JWallet::APIError => e
  warn "#{e.code} #{e.param} #{e.request_id}"
end`,
};
