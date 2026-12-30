# frozen_string_literal: true

module JWallet
  # One class per API resource, one method per operation. Parameters are the
  # API's own names as keywords.
  #
  # Every method that changes something takes idempotency_key. One is made for
  # you and reused across automatic retries; pass your own, such as your order
  # number, so that a retry after your process restarts is safe as well.
  class Service
    def initialize(http)
      @http = http
    end

    private

    def segment(id) = HttpClient.segment(id)

    # An Enumerator that follows a list page by page. The block fetches the
    # page after a given cursor; cursor names the field it is taken from.
    def every(cursor: :id)
      Enumerator.new do |items|
        after = nil
        loop do
          page = yield(after)
          page.data.each { |item| items << item }
          break if !page.has_more || page.data.empty?

          after = page.data.last[cursor]
        end
      end
    end
  end

  class Orders < Service
    # amount and currency are required; intent, merchant_reference and
    # return_url are optional.
    def create(amount:, currency:, idempotency_key: nil, **params)
      @http.post("/v1/orders", { amount:, currency:, **params }, idempotency_key:)
    end

    def retrieve(id) = @http.get("/v1/orders/#{segment(id)}")

    # One page, newest first. payment_link keeps only the orders made from
    # that link.
    def list(limit: nil, starting_after: nil, payment_link: nil)
      @http.get("/v1/orders", { limit:, starting_after:, payment_link: })
    end

    # Every order, fetching pages as you go.
    def list_all(limit: 100) = every { |after| list(limit:, starting_after: after) }

    # Pays the order by card from your server, instead of hosted checkout.
    def confirm(id, payment_method:, idempotency_key: nil)
      @http.post("/v1/orders/#{segment(id)}/confirm", { payment_method: }, idempotency_key:)
    end

    # Takes the money of an authorized order.
    def capture(id, idempotency_key: nil) = @http.post("/v1/orders/#{segment(id)}/capture", idempotency_key:)

    # Releases an authorized order without charging the buyer.
    def void(id, idempotency_key: nil) = @http.post("/v1/orders/#{segment(id)}/void", idempotency_key:)

    def retrieve_card_payment(id) = @http.get("/v1/orders/#{segment(id)}/card_payment")

    # Proof that the order is in the sealed record, to check without us.
    def retrieve_receipt(id) = @http.get("/v1/orders/#{segment(id)}/receipt")
  end

  class PaymentLinks < Service
    # title and currency are required, and amount unless pricing is open.
    def create(title:, currency:, idempotency_key: nil, **params)
      @http.post("/v1/payment_links", { title:, currency:, **params }, idempotency_key:)
    end

    def retrieve(id) = @http.get("/v1/payment_links/#{segment(id)}")

    # One page, newest first.
    def list(limit: nil, starting_after: nil) = @http.get("/v1/payment_links", { limit:, starting_after: })

    def list_all(limit: 100) = every { |after| list(limit:, starting_after: after) }

    # Changes title, description, active and quantity, only the ones given.
    # The price cannot be changed.
    def update(id, idempotency_key: nil, **params)
      @http.post("/v1/payment_links/#{segment(id)}", params, idempotency_key:)
    end
  end

  class SubscriptionPlans < Service
    # name, amount and currency are required.
    def create(name:, amount:, currency:, idempotency_key: nil, **params)
      @http.post("/v1/subscription_plans", { name:, amount:, currency:, **params }, idempotency_key:)
    end

    def retrieve(id) = @http.get("/v1/subscription_plans/#{segment(id)}")

    # One page, newest first.
    def list(limit: nil, starting_after: nil) = @http.get("/v1/subscription_plans", { limit:, starting_after: })

    def list_all(limit: 100) = every { |after| list(limit:, starting_after: after) }

    # Changes name, description and status, only the ones given. The price,
    # period and trial cannot be changed.
    def update(id, idempotency_key: nil, **params)
      @http.post("/v1/subscription_plans/#{segment(id)}", params, idempotency_key:)
    end
  end

  # Customers begin a subscription on the plan's page, so there is no create.
  class Subscriptions < Service
    def retrieve(id) = @http.get("/v1/subscriptions/#{segment(id)}")

    # One page, newest first. status and plan keep only those that match.
    def list(limit: nil, starting_after: nil, status: nil, plan: nil)
      @http.get("/v1/subscriptions", { limit:, starting_after:, status:, plan: })
    end

    def list_all(limit: 100, **filter) = every { |after| list(limit:, starting_after: after, **filter) }

    # The last 24 payments. Refund one through its order.
    def list_payments(id) = @http.get("/v1/subscriptions/#{segment(id)}/payments")

    # The last 30 times something the plan includes was used.
    def list_uses(id) = @http.get("/v1/subscriptions/#{segment(id)}/uses")

    # Uses one of what the plan includes, such as today's class.
    def use(id, idempotency_key: nil) = @http.post("/v1/subscriptions/#{segment(id)}/use", idempotency_key:)

    # Ends it when the period that was paid for is over, or at once.
    def cancel(id, immediately: nil, idempotency_key: nil)
      @http.post("/v1/subscriptions/#{segment(id)}/cancel", { immediately: }, idempotency_key:)
    end

    # From the end of the period, for so many months, or until you resume it.
    def pause(id, months: nil, idempotency_key: nil)
      @http.post("/v1/subscriptions/#{segment(id)}/pause", { months: }, idempotency_key:)
    end

    def resume(id, idempotency_key: nil) = @http.post("/v1/subscriptions/#{segment(id)}/resume", idempotency_key:)
  end

  # Invoices and quotes; kind tells them apart.
  class Invoices < Service
    # Starts a draft. Nobody sees it until you send it.
    def create(customer_name:, lines:, idempotency_key: nil, **params)
      @http.post("/v1/invoices", { customer_name:, lines:, **params }, idempotency_key:)
    end

    def retrieve(id) = @http.get("/v1/invoices/#{segment(id)}")

    # One page, newest first. kind is "invoice" unless you say "quote".
    def list(kind: nil, status: nil, search: nil, limit: nil, starting_after: nil)
      @http.get("/v1/invoices", { kind:, status:, search:, limit:, starting_after: })
    end

    def list_all(limit: 100, **filter) = every { |after| list(limit:, starting_after: after, **filter) }

    # Changes only what you pass. Once sent, only due_on and remind.
    def update(id, idempotency_key: nil, **params) = act(id, "", params, idempotency_key)

    # Numbers a draft and emails it, or with email: false leaves its url to you.
    def send(id, email: nil, idempotency_key: nil) = act(id, "/send", { email: }, idempotency_key)

    # Nobody can pay or accept it any more.
    def cancel(id, idempotency_key: nil) = act(id, "/cancel", {}, idempotency_key)

    # Deletes a draft for good.
    def discard(id, idempotency_key: nil) = act(id, "/discard", {}, idempotency_key)

    # Emails the customer again, at most once in 24 hours.
    def remind(id, idempotency_key: nil) = act(id, "/remind", {}, idempotency_key)

    # Counts money you were paid directly.
    def record_payment(id, amount:, method:, paid_on: nil, idempotency_key: nil)
      act(id, "/payments", { amount:, method:, paid_on: }, idempotency_key)
    end

    # Takes back a payment recorded by mistake.
    def remove_payment(id, payment_id, idempotency_key: nil)
      act(id, "/payments/#{segment(payment_id)}/remove", {}, idempotency_key)
    end

    private

    def act(id, action, params, idempotency_key)
      @http.post("/v1/invoices/#{segment(id)}#{action}", params, idempotency_key:)
    end
  end

  class Refunds < Service
    # Leave amount out to refund everything that is left.
    def create(order_id, amount: nil, reason: nil, idempotency_key: nil)
      @http.post("/v1/orders/#{segment(order_id)}/refunds", { amount:, reason: }, idempotency_key:)
    end

    # Every refund of one order.
    def list(order_id) = @http.get("/v1/orders/#{segment(order_id)}/refunds")

    def retrieve(id) = @http.get("/v1/refunds/#{segment(id)}")
  end

  class Balance < Service
    def retrieve(currency: nil) = @http.get("/v1/balance", { currency: })
  end

  class Holds < Service
    # status: active, released or consumed.
    def list(status: nil, currency: nil) = @http.get("/v1/holds", { status:, currency: })
  end

  class Payouts < Service
    def list(limit: nil, starting_after: nil) = @http.get("/v1/payouts", { limit:, starting_after: })

    def list_all(limit: 100) = every { |after| list(limit:, starting_after: after) }

    # One payout with a summary of what it is made of.
    def retrieve(id) = @http.get("/v1/payouts/#{segment(id)}")

    # The payments, refunds and disputes behind a payout, oldest first. limit
    # goes up to 1000.
    def list_transactions(id, limit: nil, starting_after: nil)
      @http.get("/v1/payouts/#{segment(id)}/transactions", { limit:, starting_after: })
    end

    # Every one of them, fetching pages as you go. Their net adds up to the payout.
    def list_all_transactions(id, limit: 1000)
      every { |after| list_transactions(id, limit:, starting_after: after) }
    end
  end

  class Disputes < Service
    def list(limit: nil, starting_after: nil) = @http.get("/v1/disputes", { limit:, starting_after: })

    def list_all(limit: 100) = every { |after| list(limit:, starting_after: after) }

    def retrieve(id) = @http.get("/v1/disputes/#{segment(id)}")

    # Saves evidence, and sends it when submit is true.
    def update(id, evidence: nil, submit: nil, idempotency_key: nil)
      @http.post("/v1/disputes/#{segment(id)}", { evidence:, submit: }, idempotency_key:)
    end

    # Concedes the dispute. This cannot be undone.
    def close(id, reason: nil, idempotency_key: nil)
      @http.post("/v1/disputes/#{segment(id)}/close", { reason: }, idempotency_key:)
    end
  end

  class Account < Service
    def retrieve = @http.get("/v1/account")

    # The first call needs legal_name and support_email.
    def create_onboarding_link(idempotency_key: nil, **params)
      @http.post("/v1/account/onboarding_link", params, idempotency_key:)
    end
  end

  class WebhookEndpoints < Service
    # Store the secret in the answer: no other call returns it.
    def create(url:, enabled_events: nil, idempotency_key: nil)
      @http.post("/v1/webhook_endpoints", { url:, enabled_events: }, idempotency_key:)
    end

    def list = @http.get("/v1/webhook_endpoints")

    def retrieve(id) = @http.get("/v1/webhook_endpoints/#{segment(id)}")

    def disable(id) = @http.post("/v1/webhook_endpoints/#{segment(id)}/disable")

    def list_deliveries(id, status: nil, limit: nil, starting_after: nil)
      @http.get("/v1/webhook_endpoints/#{segment(id)}/deliveries", { status:, limit:, starting_after: })
    end

    def list_all_deliveries(id, status: nil, limit: 100)
      every(cursor: :event) { |after| list_deliveries(id, status:, limit:, starting_after: after) }
    end

    # One delivery with the body that was sent and what your server answered each time.
    def retrieve_delivery(id, event_id)
      @http.get("/v1/webhook_endpoints/#{segment(id)}/deliveries/#{segment(event_id)}")
    end

    # Queues one more delivery of an event.
    def resend(id, event_id:) = @http.post("/v1/webhook_endpoints/#{segment(id)}/resend", { event_id: })

    # Queues everything that ran out of attempts, up to 1,000 at a time.
    def resend_failed(id) = @http.post("/v1/webhook_endpoints/#{segment(id)}/resend_failed")

    # Sends an invented event, signed like a real one. order.completed unless you name another.
    def send_test(id, event_type: nil) = @http.post("/v1/webhook_endpoints/#{segment(id)}/test", { event_type: })
  end
end
