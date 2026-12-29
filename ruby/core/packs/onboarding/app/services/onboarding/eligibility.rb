# frozen_string_literal: true

module Onboarding
  # The platform's decision on whether a merchant may use a product now. It
  # combines the merchant's standing, Stripe's evidence about the connected
  # account and restrictions placed by ops. Being eligible to accept payments
  # never guarantees that a particular payment will succeed.
  #
  # Pure: callers pass rows in, so the rules are testable without a database.
  module Eligibility
    PRODUCTS = %w[accept_payments receive_payouts].freeze

    module_function

    # merchant: onboarding.merchants row. account: onboarding.connected_accounts
    # row or nil. restrictions: active onboarding.restrictions rows.
    # Returns {"accept_payments" => {"eligible" => bool, "reasons" => [...]}, ...}.
    def decide(merchant:, account:, restrictions:)
      evidence = account_reasons(account)
      PRODUCTS.to_h do |product|
        reasons = standing_reasons(merchant) + restriction_reasons(product, restrictions)
        reasons += evidence + product_reasons(product, account) unless test_payments?(product, merchant)
        [product, { "eligible" => reasons.empty?, "reasons" => reasons }]
      end
    end

    # A new business tries its first payment before it verifies anything: test
    # payments move no real money. Paying out still needs a verified account.
    def test_payments?(product, merchant)
      product == "accept_payments" && merchant[:mode] == "TEST"
    end

    def standing_reasons(merchant)
      merchant[:status] == "ACTIVE" ? [] : ["merchant_#{merchant[:status].downcase}"]
    end

    def account_reasons(account)
      return ["no_connected_account"] if account.nil? || account[:stripe_account_id].nil?

      reasons = []
      requirements = parse(account[:requirements])
      reasons << "stripe_disabled:#{requirements['disabled_reason']}" if requirements["disabled_reason"]
      reasons << "requirements_past_due" if Array(requirements["past_due"]).any?
      # Separate charges and transfers: money reaches the merchant only by
      # transfer, so taking payments we could never pay out is refused.
      transfers = parse(account[:capabilities])["transfers"] || "inactive"
      reasons << "capability_transfers_#{transfers}" unless transfers == "active"
      reasons
    end

    def product_reasons(product, account)
      return [] unless product == "receive_payouts" && account && account[:stripe_account_id]

      account[:payouts_enabled] ? [] : ["payouts_disabled"]
    end

    def restriction_reasons(product, restrictions)
      restrictions.select { |r| r[:product] == product }.map { |r| "restricted:#{r[:reason]}" }
    end

    def parse(json)
      return json if json.is_a?(Hash)
      return {} if json.nil?

      JSON.parse(json.to_s)
    end
  end
end
