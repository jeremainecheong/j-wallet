# frozen_string_literal: true

module Jwallet
  module Mailer
    # Believable data for every template: bin/mail preview, and the specs that
    # render each one.
    module Samples
      ID = "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f"
      AT = "2026-12-29T08:30:00Z"
      MONEY = { "amount_minor" => 12_850, "currency" => "USD", "at" => AT }.freeze
      SHOP = { "merchant" => "Kinfolk Coffee" }.freeze
      CARD = { "brand" => "visa", "last4" => "4242" }.freeze

      BANK = { "bank_name" => "Maple Bank", "last4" => "6789" }.freeze

      DATA = {
        "sign_in_code" => { "code" => "481920" },
        "team_sign_in_code" => { "code" => "730164" },
        "team_invite" => { "organisation" => "Kinfolk Coffee", "inviter" => "Mei Tan", "role" => "ADMIN", "token" => "sample" },
        "welcome" => {},
        "receipt" => { **MONEY, **SHOP, "merchant_reference" => "INV-2041", "order_id" => ID, "paid_at" => AT,
                                        "payments" => [{ "method" => "WALLET", "amount_minor" => 5_000 },
                                                       { "method" => "CARD", "amount_minor" => 7_850, **CARD }] },
        "refund" => { **MONEY, **SHOP, **CARD, "order_id" => ID, "refunded_at" => AT, "method" => "CARD" },
        "top_up" => { **MONEY, **CARD },
        "auto_top_up" => { **MONEY, **BANK },
        "top_up_returned" => { **MONEY, **BANK, "return_code" => "insufficient_funds", "owed_minor" => 4_200 },
        "bank_account_added" => BANK, "bank_account_removed" => BANK,
        "money_received" => { **MONEY, "counterparty" => "ana@example.com" },
        "money_requested" => { **MONEY, "requester" => "ines@example.com", "note" => "Dinner on Friday", "request_id" => ID,
                                        "expires_at" => "2027-01-12T08:30:00Z", "new_here" => true },
        "request_reminder" => { **MONEY, **SHOP, "requester" => "ines@example.com", "note" => "", "request_id" => ID,
                                                 "expires_at" => "2027-01-12T08:30:00Z" },
        "request_declined" => { **MONEY, "counterparty" => "ben@example.com", "note" => "Dinner on Friday" },
        "money_sent" => { **MONEY, "counterparty" => "ben@example.com" },
        "shop_message" => { **SHOP, "title" => "We saved your seat", "body" => "The autumn beans are in.\n\nCome by.",
                                    "stop_code" => "sample", "name" => "Ines", "link_code" => "sample2345" },
        "card_added" => CARD, "card_removed" => CARD, "signed_out_everywhere" => {},
        "passkey_added" => { "device" => "iPhone" }, "passkey_removed" => { "device" => "iPhone" },
        "api_key_created" => { **SHOP, "prefix" => "sk_test_Ab3x" },
        "payout_paid" => { **MONEY, **SHOP, "payout_id" => ID },
        "payout_failed" => { **MONEY, **SHOP, "payout_id" => ID },
        "payout_slower" => { **MONEY, **SHOP, "payout_id" => ID, "waived_fee_minor" => 196 },
        "payout_account_changed" => { **SHOP, "bank_name" => "First Bank", "last4" => "6789", "changed_at" => AT },
        "dispute_opened" => { **MONEY, **SHOP, "dispute_id" => ID, "reason" => "product_not_received",
                                               "evidence_due_by" => "2027-01-08T23:59:00Z" },
        "dispute_closed" => { **MONEY, **SHOP, "dispute_id" => ID, "disposition" => "WON" },
        "invoice_paid" => { **MONEY, **SHOP, "number" => "JW-0001", "description" => "1 x J-Wallet Growth (at $49.00 / month)",
                                             "at" => "2027-01-01T09:00:00Z" },
        "billing_failed" => { "plan" => "Growth" }
      }.freeze

      module_function

      def each_message(config: Mailer.config)
        DATA.each { |name, data| yield name, Mailer.render(name, data, id: ID, to: "you@example.com", config:) }
      end
    end
  end
end
