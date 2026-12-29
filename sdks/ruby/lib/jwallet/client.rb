# frozen_string_literal: true

module JWallet
  # Use it on your server only: the API key must never reach a browser.
  class Client
    attr_reader :orders, :payment_links, :invoices, :subscription_plans, :subscriptions, :refunds, :balance, :holds, :payouts,
                :disputes, :account, :webhook_endpoints

    # api_key defaults to JWALLET_API_KEY and base_url to JWALLET_BASE_URL,
    # then the local sandbox. A lost connection, a 429 or a 5xx is retried
    # max_retries times. timeout is seconds per attempt.
    def initialize(api_key: nil, base_url: nil, api_version: API_VERSION, max_retries: 2, timeout: 30)
      http = HttpClient.new(api_key:, base_url:, api_version:, max_retries:, timeout:)
      @orders = Orders.new(http)
      @payment_links = PaymentLinks.new(http)
      @subscription_plans = SubscriptionPlans.new(http)
      @subscriptions = Subscriptions.new(http)
      @invoices = Invoices.new(http)
      @refunds = Refunds.new(http)
      @balance = Balance.new(http)
      @holds = Holds.new(http)
      @payouts = Payouts.new(http)
      @disputes = Disputes.new(http)
      @account = Account.new(http)
      @webhook_endpoints = WebhookEndpoints.new(http)
    end
  end
end
