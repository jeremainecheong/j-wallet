# frozen_string_literal: true

module Types
  # Buyer queries.
  class QueryType < BaseObject
    graphql_name "Query"

    field :viewer, BuyerType, description: "The signed-in buyer, or null"

    field :checkout, CheckoutType, description: "An order and the ways the buyer can pay it; null if no such order" do
      argument :order_id, ID, required: true
    end

    field :order_preview, OrderType,
          description: "An order by id, readable before sign-in so a buyer sees what and whom they pay; null if no such order" do
      argument :order_id, ID, required: true
    end

    field :money_request, MoneyRequestType,
          description: "A money request by id, readable before sign-in by whoever has its link; null if no such request" do
      argument :id, ID, required: true
    end

    field :payment_link, PaymentLinkType,
          description: "What a payment link sells, readable by anyone with its address; null if there is no such link" do
      argument :code, String, required: true
    end

    field :till_sale, TillSaleType,
          description: "A sale at a shop's counter, readable by whoever scanned its code; null if there is no such sale" do
      argument :code, String, required: true
    end

    field :store, StoreType, description: "A shop's online store; null if there is none at this address" do
      argument :slug, String, required: true
    end

    field :store_order, StoreOrderType,
          description: "An order placed ahead, readable by whoever has its address; null if there is no such order" do
      argument :code, String, required: true
    end

    field :invoice, InvoiceType,
          description: "An invoice or quote, readable by whoever has its address; null if there is none" do
      argument :code, String, required: true
    end

    field :guest_payment, PaymentAttemptType,
          description: "A card payment made without an account, from the token payAsGuest returned; null once it expires" do
      argument :token, String, required: true
    end

    field :order_reward, OrderRewardType,
          description: "What the order's shop gives back for paying, readable before sign-in; null if nothing" do
      argument :order_id, ID, required: true
    end

    field :payment_link_reward, OrderRewardType,
          description: "The same for a payment link, before there is an order; usable is capped by what the buyer will pay" do
      argument :code, String, required: true
    end

    field :till_sale_reward, OrderRewardType,
          description: "The same for a sale at the counter; usable covers what was sold, never the tip" do
      argument :code, String, required: true
    end

    field :shop_deals, ShopDealsType,
          description: "What a shop sells ahead for more than it costs, readable before sign-in; null if nothing" do
      argument :shop, DealShopInput, required: true
      argument :currency, String, required: false, default_value: "USD"
    end

    field :earned_reward, EarnedRewardType,
          description: "What a finished payment earned, or null. For the buyer who paid the order, or, with the token from \
payAsGuest, for whoever paid without an account" do
      argument :order_id, ID, required: false
      argument :guest_token, String, required: false
    end

    field :shop_consent, ShopConsentType,
          description: "What the buyer agreed to with the shop of an order they paid; null if they paid no such order" do
      argument :order_id, ID, required: true
    end

    field :subscription_offer, SubscriptionOfferType,
          description: "What joining a plan means, readable by anyone with its address; null if there is no such plan" do
      argument :code, String, required: true
    end

    field :subscription, SubscriptionDetailsType,
          description: "One of the signed-in buyer's subscriptions with its payments; null if there is none" do
      argument :id, ID, required: true
    end

    field :payment_attempt, PaymentAttemptType, description: "A card payment attempt; null if no such attempt" do
      argument :id, ID, required: true
    end

    field :topup, TopupType, description: "One of the signed-in buyer's top-ups; null if not theirs or no such top-up" do
      argument :id, ID, required: true
    end

    field :demo_inbox, [DemoEmailType], description: "Sandbox only: emails sent, newest first; null where email is real" do
      argument :to, String, required: false, description: "Only emails to this address"
    end

    field :demo_email, DemoEmailType, description: "Sandbox only: one sent email with its body" do
      argument :id, ID, required: true
    end

    def demo_inbox(to: nil)
      return unless context[:demo_inbox]

      core.emails.list_demo_inbox(Jwallet::Core::V1::ListDemoInboxRequest.new(recipient: to.to_s), deadline: core_deadline).emails
    rescue GRPC::FailedPrecondition
      nil
    end

    def demo_email(id:)
      return unless context[:demo_inbox]

      core.emails.get_demo_email(Jwallet::Core::V1::GetDemoEmailRequest.new(id:), deadline: core_deadline).email
    rescue GRPC::FailedPrecondition, GRPC::NotFound
      nil
    end

    def viewer
      open_wallet!
      context[:buyer_id] && { id: context[:buyer_id] }
    end

    # Order ids are random UUIDs handed to the buyer by the merchant, so
    # knowing the id is what lets a buyer see the order (like a checkout link).
    def checkout(order_id:)
      buyer_id = buyer_id!
      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return unless order

      reward = reward_for(order_id)&.usable_minor.to_i
      { order:, funding_options: Checkout.funding_options(core, buyer_id:, order:, reward:, deadline: core_deadline) }
    end

    def shop_consent(order_id:)
      core.customers.get_shop_consent(Jwallet::Core::V1::GetShopConsentRequest.new(buyer_id: buyer_id!, order_id:),
                                      deadline: core_deadline)
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end

    # An extra on the page: when core cannot say, checkout goes on without it.
    def shop_deals(shop:, currency:)
      request = Jwallet::Core::V1::ListShopDealsRequest.new(**shop.to_h, currency:)
      found = core.deals.list_shop_deals(request, deadline: core_deadline)
      found unless found.deals.empty?
    rescue GRPC::BadStatus => e
      Rails.logger.warn("deals left out: #{e.class}") unless e.is_a?(GRPC::NotFound) || e.is_a?(GRPC::InvalidArgument)
      nil
    end

    def order_reward(order_id:) = offer(reward_for(order_id))

    # A buyer sees what became theirs; a payer without an account, what they can claim.
    def earned_reward(order_id: nil, guest_token: nil)
      buyer_id = ""
      if guest_token
        attempt = guest_payment(token: guest_token) or return
        order_id = attempt.order_id
      else
        buyer_id = buyer_id!
      end
      core.rewards.get_earned_reward(Jwallet::Core::V1::GetEarnedRewardRequest.new(order_id: order_id.to_s, buyer_id:),
                                     deadline: core_deadline)
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end

    def payment_link_reward(code:) = offer_before_order(payment_link_code: code)
    def till_sale_reward(code:) = offer_before_order(till_sale_code: code)

    # The checkout link itself is the capability: the same order id that
    # opens checkout shows the amount and merchant, nothing about any buyer.
    def order_preview(order_id:)
      Checkout.find_order(core, order_id, deadline: core_deadline)
    end

    def money_request(id:)
      open_wallet!
      MoneyRequests.find(core, id, viewer_id: context[:buyer_id], deadline: core_deadline)
    end

    def payment_link(code:)
      request = Jwallet::Core::V1::ResolvePaymentLinkRequest.new(code:)
      core.payment_links.resolve_payment_link(request, deadline: core_deadline).payment_link
    rescue GRPC::NotFound
      nil
    end

    def till_sale(code:)
      core.till.resolve_till_sale(Jwallet::Core::V1::ResolveTillSaleRequest.new(code:), deadline: core_deadline)
    rescue GRPC::NotFound
      nil
    end

    def store(slug:)
      core.store.resolve_store(Jwallet::Core::V1::ResolveStoreRequest.new(slug:), deadline: core_deadline)
    rescue GRPC::NotFound
      nil
    end

    def store_order(code:)
      core.store.resolve_store_order(Jwallet::Core::V1::ResolveStoreOrderRequest.new(code:), deadline: core_deadline)
    rescue GRPC::NotFound
      nil
    end

    def subscription_offer(code:)
      open_wallet!
      Subscriptions.offer(core, code:, buyer_id: context[:buyer_id], deadline: core_deadline)
    end

    def subscription(id:) = Subscriptions.find(core, id:, buyer_id: buyer_id!, deadline: core_deadline)

    def invoice(code:)
      core.invoices.resolve_invoice(Jwallet::Core::V1::ResolveInvoiceRequest.new(code:), deadline: core_deadline).invoice
    rescue GRPC::NotFound
      nil
    end

    def guest_payment(token:)
      attempt_id = context.fetch(:guest_tokens).attempt_id(token) or return
      Checkout.find_attempt(core, attempt_id, deadline: core_deadline)
    end

    # Attempt ids are random UUIDs returned only to the buyer who started the
    # attempt, like order ids.
    # Only the buyer's own attempts: an order payment they started, or a
    # top-up of their wallet. Anything else reads as missing, so attempt ids
    # (and the 3-D Secure client secret) do not leak across buyers.
    def payment_attempt(id:)
      buyer_id = buyer_id!
      attempt = Checkout.find_attempt(core, id, deadline: core_deadline)
      attempt if attempt && Checkout.own_attempt?(core, attempt, buyer_id:, deadline: core_deadline)
    end

    # Top-ups are checked against the buyer's own wallet in their currency.
    def topup(id:)
      buyer_id = buyer_id!
      topup = core.funding.get_topup(Jwallet::Core::V1::GetTopupRequest.new(id:), deadline: core_deadline).topup
      own = Checkout.wallet_id(core, buyer_id:, currency: topup.amount.currency, deadline: core_deadline)
      topup if topup.wallet_id == own
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end

    private

    def offer(found)
      return unless found

      currency = found.reward.credit.currency
      { shop: found.reward, usable: Jwallet::Core::V1::Money.new(amount_minor: found.usable_minor, currency:) }
    end

    def offer_before_order(**subject)
      return if subject.values.any?(&:blank?)

      offer(Checkout.reward(core, **subject, buyer_id: context[:buyer_id], deadline: core_deadline))
    end

    # checkout and orderReward are read together, so core is asked once.
    def reward_for(order_id)
      found = context[:order_rewards] ||= {}
      return found[order_id] if found.key?(order_id)

      found[order_id] = Checkout.reward(core, order_id:, buyer_id: context[:buyer_id], deadline: core_deadline)
    end
  end
end
