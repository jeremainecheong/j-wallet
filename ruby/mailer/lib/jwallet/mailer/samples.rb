# frozen_string_literal: true

module Jwallet
  module Mailer
    # Believable data for every template: bin/mail preview, and the specs that
    # render each one.
    module Samples
      ID = "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f"
      AT = "2026-12-29T08:30:00Z"
      MONEY = { "amount_minor" => 12_850, "currency" => "USD", "at" => AT }.freeze
      SHOP = { "merchant" => "Kinfolk Goods" }.freeze
      CARD = { "brand" => "visa", "last4" => "4242" }.freeze

      BANK = { "bank_name" => "Maple Bank", "last4" => "6789" }.freeze

      PASS = { **SHOP, "subscription_id" => ID, "plan" => "Class pass", "amount_minor" => 2_500, "currency" => "USD",
                       "period_unit" => "MONTH", "period_count" => 1 }.freeze
      SOON = "2027-01-28T08:30:00Z"

      INVOICE = { **SHOP, "number" => "INV-0042", "code" => "k7m2p9xq4rt8w3hn5cbz", "customer" => "Ada Lowe", "currency" => "USD",
                          "amount_minor" => 44_000, "due_now_minor" => 10_000, "due_on" => "2027-01-31" }.freeze
      INVOICE_NEWS = { **SHOP, "customer" => "Ada Lowe", "currency" => "USD", "invoice_id" => ID }.freeze

      DATA = {
        "sign_in_code" => { "code" => "481920" },
        "team_sign_in_code" => { "code" => "730164" },
        "confirm_code" => { "code" => "295713", "action" => "delete" },
        "deletion_scheduled" => { "due_at" => "2027-01-12T08:30:00Z" }, "deletion_cancelled" => {},
        "deletion_held" => { "blockers" => %w[money_left dispute_open] },
        "team_invite" => { "organisation" => "Kinfolk Goods", "inviter" => "Mei Tan", "role" => "ADMIN", "token" => "sample" },
        "help_received" => { "reference" => "H-7K4PQ2", "token" => "sample" },
        "help_reply" => { "reference" => "H-7K4PQ2", "token" => "sample",
                          "answer" => "Hello Ines,\n\nYour refund left the shop this morning. Cards can take days to show it." },
        "welcome" => {},
        "receipt" => { **MONEY, **SHOP, "merchant_reference" => "INV-2041", "order_id" => ID, "paid_at" => AT,
                                        "tax_number" => "M9-0012345-6",
                                        "taxes" => [{ "name" => "GST", "percent_ppm" => 90_000, "amount_minor" => 1_061 }],
                                        "payments" => [{ "method" => "WALLET", "amount_minor" => 5_000 },
                                                       { "method" => "CARD", "amount_minor" => 7_850, **CARD }] },
        "reward_kept" => { **SHOP, "kind" => "CASHBACK", "earned_minor" => 45, "currency" => "USD", "days" => 30 },
        "gift_card" => { **MONEY, **SHOP, "from_name" => "Theo", "to_name" => "Ana",
                                          "message" => "Happy birthday! Pick something you love.",
                                          "code" => "sample2345sample" },
        "gift_card_bought" => { **MONEY, **SHOP, "to_name" => "Ana", "to_email" => "ana@example.com",
                                                 "code" => "sample2345sample" },
        "order_ready" => { **SHOP, "number" => "K47", "code" => "sample2345", "address" => "12 Elm Street",
                                   "pickup_note" => "Ring the bell at the side door." },
        "order_cancelled" => { **SHOP, "number" => "K47", "code" => "sample2345" },
        "refund" => { **MONEY, **SHOP, **CARD, "order_id" => ID, "refunded_at" => AT, "method" => "CARD" },
        "top_up" => { **MONEY, **CARD },
        "auto_top_up" => { **MONEY, **BANK }, "auto_top_up_stopped" => MONEY,
        "top_up_returned" => { **MONEY, **BANK, "return_code" => "insufficient_funds", "owed_minor" => 4_200 },
        "bank_account_added" => BANK, "bank_account_removed" => BANK,
        "planned_payment_short" => { **MONEY, "destination" => "tom@example.com", "due_on" => "2027-01-01",
                                              "free_minor" => 1_250 },
        "planned_payment_missed" => { **MONEY, "destination" => "tom@example.com", "due_on" => "2027-01-01",
                                               "why" => "There was not enough in your balance", "paused" => false },
        "budget_reached" => { "currency" => "USD", "shop" => "Kinfolk Goods", "month" => "2027-01-01", "level" => 80,
                              "budget_minor" => 6_000, "spent_minor" => 4_920 },
        "pot_goal_reached" => { **MONEY, "pot" => "Lisbon in May", "pot_id" => ID, "since" => "2026-09-02T08:30:00Z" },
        "money_received" => { **MONEY, "counterparty" => "ana@example.com" },
        "money_requested" => { **MONEY, "requester" => "ines@example.com", "note" => "Dinner on Friday", "request_id" => ID,
                                        "expires_at" => "2027-01-12T08:30:00Z", "new_here" => true },
        "request_reminder" => { **MONEY, **SHOP, "requester" => "ines@example.com", "note" => "", "request_id" => ID,
                                                 "expires_at" => "2027-01-12T08:30:00Z" },
        "request_declined" => { **MONEY, "counterparty" => "ben@example.com", "note" => "Dinner on Friday" },
        "money_sent" => { **MONEY, "counterparty" => "ben@example.com" },
        "shop_message" => { **SHOP, "title" => "We saved your seat", "body" => "The autumn beans are in.\n\nCome by.",
                                    "stop_code" => "sample", "name" => "Ines", "link_code" => "sample2345",
                                    "reward" => { "credit" => 450, "stamps" => 0, "currency" => "USD", "expires_at" => AT } },
        "card_added" => CARD, "card_removed" => CARD, "signed_out_everywhere" => {},
        "new_browser" => { "at" => AT },
        "check_passed" => { "what" => "transfer", **MONEY }, "check_failed" => { "what" => "payout", **MONEY },
        "passkey_added" => { "device" => "iPhone" }, "passkey_removed" => { "device" => "iPhone" },
        "api_key_created" => { **SHOP, "prefix" => "sk_test_Ab3x" },
        "sales_report" => { **SHOP, "every" => "WEEK", "from" => "2026-12-21", "to" => "2026-12-27", "currency" => "USD",
                                    "orders" => 184, "sales_minor" => 241_350, "refunds_minor" => 1_850, "kept_minor" => 232_214,
                                    "before_minor" => 215_020, "tax_minor" => 17_240, "best_day" => "2026-12-26",
                                    "items" => [{ "name" => "Linen napkins", "quantity" => 96 },
                                                { "name" => "Beeswax candle", "quantity" => 41 }] },
        "payout_paid" => { **MONEY, **SHOP, "payout_id" => ID },
        "payout_failed" => { **MONEY, **SHOP, "payout_id" => ID },
        "payout_slower" => { **MONEY, **SHOP, "payout_id" => ID, "waived_fee_minor" => 196 },
        "payout_account_changed" => { **SHOP, "bank_name" => "First Bank", "last4" => "6789", "changed_at" => AT },
        "dispute_opened" => { **MONEY, **SHOP, "dispute_id" => ID, "reason" => "product_not_received",
                                               "evidence_due_by" => "2027-01-08T23:59:00Z" },
        "dispute_closed" => { **MONEY, **SHOP, "dispute_id" => ID, "disposition" => "WON" },
        "invoice_paid" => { **MONEY, **SHOP, "number" => "JW-0001", "description" => "1 x J-Wallet Growth (at $49.00 / month)",
                                             "at" => "2027-01-01T09:00:00Z" },
        "subscription_started" => { **PASS, "trial_until" => SOON },
        "subscription_reminder" => { **PASS, "at" => SOON, "after" => "TRIALING" },
        "subscription_balance_low" => { **PASS, "at" => SOON, "balance_minor" => 640 },
        "subscription_payment_failed" => { **PASS, "failure_code" => "expired_card", "next_try_at" => nil, "ends_at" => SOON },
        "subscription_pausing" => { **PASS, "pauses_at" => SOON, "resumes_at" => "2027-02-28T08:30:00Z", "by" => "BUYER" },
        "subscription_ending" => { **PASS, "ends_at" => SOON, "by" => "BUYER" },
        "subscription_switched" => { **PASS, "from" => "Small pass", "next_at" => SOON,
                                             "paid_minor" => 1_650, "credit_minor" => 850 },
        "subscription_switching" => { **PASS, "from" => "Large pass", "at" => SOON },
        "subscription_ended" => { **PASS, "reason" => "payment_failed" },
        "invoice_sent" => INVOICE, "invoice_reminder" => { **INVOICE, "days_left" => -3 },
        "quote_sent" => { **INVOICE, "number" => "QUO-0007" }, "quote_reminder" => { **INVOICE, "number" => "QUO-0007" },
        "customer_paid_invoice" => { **INVOICE_NEWS, "number" => "INV-0042", "amount_minor" => 10_000,
                                                     "remaining_minor" => 34_000 },
        "quote_answered" => { **INVOICE_NEWS, "number" => "QUO-0007", "amount_minor" => 44_000, "accepted" => true },
        "billing_failed" => { "plan" => "Growth" }
      }.freeze

      module_function

      def each_message(config: Mailer.config)
        DATA.each { |name, data| yield name, Mailer.render(name, data, id: ID, to: "you@example.com", config:) }
      end
    end
  end
end
