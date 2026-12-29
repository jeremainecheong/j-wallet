# J-Wallet for Python

For Python 3.11 and later. No dependencies. Use it on your server only.

```python
from jwallet import JWallet

jwallet = JWallet()  # reads JWALLET_API_KEY

order = jwallet.orders.create(
    amount=4200,
    currency="usd",
    merchant_reference="order-1001",
    return_url="https://shop.example/thanks",
    idempotency_key="order-1001",
)
# Send the buyer to order["checkout_url"].
```

Amounts are in the smallest unit of the currency, so 4200 is $42.00. Answers are
plain dictionaries, with types in `jwallet.types`.

## Webhooks

Pass the raw body, before anything parses it:

```python
from jwallet import SignatureVerificationError, webhooks


@app.post("/webhooks")
def receive():
    try:
        event = webhooks.construct_event(request.get_data(), request.headers.get("JWallet-Signature"), WEBHOOK_SECRET)
    except SignatureVerificationError:
        return "", 400
    if event["type"] == "order.completed":
        fulfil(event["data"]["order"])
    return "", 200
```

`webhooks.generate_test_header(body, secret)` signs a body for your own tests.

## Lists and errors

```python
for order in jwallet.orders.list_all():
    print(order["id"])

try:
    jwallet.orders.capture(order_id)
except APIError as error:
    print(error.code, error.param, error.request_id)
```

`APIError`, `AuthenticationError`, `InvalidRequestError`, `NotFoundError`,
`ConflictError`, `IdempotencyError`, `RateLimitError` and `ConnectionError` are
all importable from `jwallet`. After a `ConnectionError`, repeat the call with
its `idempotency_key`.

## Options

`JWallet(api_key=, base_url=, api_version=, max_retries=, timeout=)`. The base URL
defaults to `JWALLET_BASE_URL`, then to the local sandbox at
`http://localhost:3001`. `timeout` is in seconds.
