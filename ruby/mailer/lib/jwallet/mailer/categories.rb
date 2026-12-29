# frozen_string_literal: true

module Jwallet
  module Mailer
    # What kind of email a template is: how soon it is sent, and whether the
    # person may turn it off. Emails someone must act on (codes, security
    # notices, a dispute with a deadline, a failed payout) cannot be.
    Category = Data.define(:name, :priority, :audience, :title, :description) do
      def optional? = !audience.nil?
    end

    module Categories
      ALL = [
        ["sign_in", 0, nil, "Sign-in codes", nil],
        ["security", 1, nil, "Security notices", nil],
        ["account", 1, nil, "Account notices", nil],
        ["invoices", 1, nil, "Invoices and quotes from shops", nil],
        ["receipts", 2, "buyer", "Receipts", "When you pay a shop"],
        ["refunds", 2, "buyer", "Refunds", "When a shop sends money back"],
        ["transfers", 2, "buyer", "Wallet money", "Top-ups, and money sent or received"],
        ["requests", 1, "buyer", "Requests", "When someone asks you for money, or says no to you"],
        ["pickups", 1, "buyer", "Orders to pick up", "When something you ordered ahead is ready"],
        ["savings", 2, "buyer", "Savings and budgets", "When a pot reaches its goal, or a budget is nearly used"],
        ["shops", 3, "buyer", "Messages from shops", "When a shop you agreed to hear from writes to you"],
        ["reports", 3, nil, "Sales reports", nil],
        ["payouts", 2, "merchant", "Payouts", "When a payout reaches your bank"],
        ["disputes", 2, "merchant", "Dispute results", "When a dispute is won, lost or closed"],
        ["invoice_news", 2, "merchant", "Invoices", "When a customer pays an invoice or answers a quote"]
      ].to_h do |name, priority, audience, title, description|
        [name, Category.new(name:, priority:, audience:, title:, description:)]
      end.freeze

      module_function

      def fetch(name) = ALL.fetch(name)

      # The categories this kind of owner may turn off, in display order.
      def optional_for(audience) = ALL.values.select { it.audience == audience }
    end
  end
end
