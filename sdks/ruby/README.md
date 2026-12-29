# J-Wallet for Ruby

For Ruby 3.2 and later. No dependencies. Use it on your server only.

```ruby
require "jwallet"

jwallet = JWallet::Client.new # reads JWALLET_API_KEY

order = jwallet.orders.create(
  amount: 4200, currency: "usd", merchant_reference: "order-1001",
  return_url: "https://shop.example/thanks", idempotency_key: "order-1001"
)
redirect_to order.checkout_url, allow_other_host: true
```

Amounts are in the smallest unit of the currency, so 4200 is $42.00. Fields read
as methods, `order.status`, or with brackets, `order[:status]`.

## Webhooks

Pass the raw body, before anything parses it:

```ruby
def receive
  event = JWallet::Webhook.construct_event(request.raw_post, request.headers["JWallet-Signature"],
                                           ENV.fetch("JWALLET_WEBHOOK_SECRET"))
  fulfil(event.data.order) if event.type == "order.completed"
  head :ok
rescue JWallet::SignatureVerificationError
  head :bad_request
end
```

`JWallet::Webhook.generate_test_header(body, secret)` signs a body for your own
tests.

## Lists and errors

```ruby
jwallet.orders.list_all.first(500).each { |order| puts order.id }

begin
  jwallet.orders.capture(id)
rescue JWallet::ConflictError => e
  puts e.code, e.request_id
end
```

`AuthenticationError`, `InvalidRequestError`, `NotFoundError`, `ConflictError`,
`IdempotencyError` and `RateLimitError` are all `JWallet::APIError`s. After a
`JWallet::ConnectionError`, repeat the call with its `idempotency_key`.

## Options

`JWallet::Client.new(api_key:, base_url:, api_version:, max_retries:, timeout:)`.
The base URL defaults to `JWALLET_BASE_URL`, then to the local sandbox at
`http://localhost:3001`. `timeout` is in seconds.
