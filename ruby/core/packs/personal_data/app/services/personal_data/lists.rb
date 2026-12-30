# frozen_string_literal: true

module PersonalData
  # The lists in a download, each the query that writes it.
  module Lists
    # Each way of paying has its own index. Asked with OR, the database reads every payment there is.
    PAYMENTS = <<~SQL
      SELECT id FROM payments.payments WHERE wallet_id IN (SELECT id FROM wallet.wallets WHERE owner_id = :id)
      UNION SELECT id FROM payments.payments WHERE buyer_id = :id
      UNION SELECT id FROM payments.payments
             WHERE payment_attempt_id IS NOT NULL AND payment_attempt_id IN (SELECT id FROM payments.payment_attempts WHERE buyer_id = :id)
    SQL

    # What each list holds. :id is the buyer, :email their address.
    ALL = {
      "payments" => <<~SQL,
        SELECT o.created_at AS at, m.name AS shop, o.merchant_reference AS reference, p.amount, p.currency, lower(p.method) AS paid_with,
               lower(p.status) AS status, p.reward_amount AS reward_used
          FROM payments.payments AS p JOIN orders.orders AS o ON o.id = p.order_id JOIN onboarding.merchants AS m ON m.id = o.merchant_id
         WHERE p.id IN (#{PAYMENTS})
         ORDER BY p.created_at DESC LIMIT :limit
      SQL
      "refunds" => <<~SQL,
        SELECT r.created_at AS at, m.name AS shop, r.amount, r.currency, lower(r.status) AS status
          FROM payments.refunds AS r JOIN orders.orders AS o ON o.id = r.order_id
          JOIN onboarding.merchants AS m ON m.id = o.merchant_id
         WHERE r.payment_id IN (#{PAYMENTS})
         ORDER BY r.created_at DESC LIMIT :limit
      SQL
      "orders_to_pick_up" => <<~SQL,
        SELECT s.created_at AS at, m.name AS shop, s.number, s.customer AS name_given, s.note, s.pickup_at, lower(s.stage) AS stage
          FROM orders.store_orders AS s JOIN onboarding.merchants AS m ON m.id = s.merchant_id
         WHERE s.buyer_id = :id OR s.email = :email ORDER BY s.created_at DESC LIMIT :limit
      SQL
      "invoices_sent_to_you" => <<~SQL,
        SELECT i.sent_at AS at, m.name AS shop, lower(i.kind) AS kind, i.number, i.customer_name AS name_on_it,
               i.customer_address AS address_on_it, i.total AS amount, i.currency, i.due_on::STRING AS due_on, i.paid_at
          FROM orders.invoices AS i JOIN onboarding.merchants AS m ON m.id = i.merchant_id
         WHERE i.customer_email = :email AND i.sent_at IS NOT NULL ORDER BY i.sent_at DESC LIMIT :limit
      SQL
      "top_ups" => <<~SQL,
        SELECT t.created_at AS at, t.amount, t.currency, lower(t.method) AS paid_with, lower(t.status) AS status, t.auto AS automatic
          FROM wallet.topups AS t JOIN wallet.wallets AS w ON w.id = t.wallet_id WHERE w.owner_id = :id
         ORDER BY t.created_at DESC LIMIT :limit
      SQL
      "automatic_top_ups" => <<~SQL,
        SELECT a.agreed_at, a.threshold AS when_below, a.amount, a.monthly_cap AS at_most_a_month, a.currency,
               IF(a.card_id IS NULL, 'bank', 'card') AS paid_with, lower(a.status) AS status
          FROM wallet.auto_topups AS a JOIN wallet.wallets AS w ON w.id = a.wallet_id WHERE w.owner_id = :id LIMIT :limit
      SQL
      "transfers" => <<~SQL,
        SELECT t.created_at AS at, t.amount, t.currency, IF(f.owner_id = :id, 'sent', 'received') AS direction,
               IF(f.owner_id = :id, tb.email, fb.email) AS other_person
          FROM wallet.transfers AS t JOIN wallet.wallets AS f ON f.id = t.from_wallet_id JOIN wallet.wallets AS w ON w.id = t.to_wallet_id
          LEFT JOIN identity.buyer_accounts AS fb ON fb.buyer_id = f.owner_id
          LEFT JOIN identity.buyer_accounts AS tb ON tb.buyer_id = w.owner_id
         WHERE t.id IN (SELECT id FROM wallet.transfers WHERE from_wallet_id IN (SELECT id FROM wallet.wallets WHERE owner_id = :id)
                        UNION SELECT id FROM wallet.transfers WHERE to_wallet_id IN (SELECT id FROM wallet.wallets WHERE owner_id = :id))
         ORDER BY t.created_at DESC LIMIT :limit
      SQL
      "money_requests" => <<~SQL,
        SELECT r.created_at AS at, r.amount, r.currency, lower(r.status) AS status, IF(r.requester_id = :id, 'asked', 'was asked') AS direction,
               IF(r.requester_id = :id, r.payer_email, b.email) AS other_person, a.note
          FROM wallet.money_requests AS r JOIN wallet.asks AS a ON a.id = r.ask_id
          LEFT JOIN identity.buyer_accounts AS b ON b.buyer_id = r.requester_id
         WHERE r.requester_id = :id OR r.payer_email = :email ORDER BY r.created_at DESC LIMIT :limit
      SQL
      "rewards" => <<~SQL,
        SELECT m.name AS shop, r.visits, r.stamps, r.credit AS amount, r.currency, r.last_visit_at, r.expires_at
          FROM rewards.members AS r JOIN onboarding.merchants AS m ON m.id = r.merchant_id
         WHERE r.buyer_id = :id ORDER BY r.last_visit_at DESC LIMIT :limit
      SQL
      "gift_cards_and_prepaid_money" => <<~SQL,
        SELECT c.created_at AS bought_at, m.name AS shop, IF(c.kind = 'GIFT_CARD', 'gift card', 'deal') AS kind, c.value AS worth,
               c.balance AS amount, c.currency, lower(c.status) AS status
          FROM prepaid.credits AS c JOIN onboarding.merchants AS m ON m.id = c.merchant_id
         WHERE c.owner_id = :id ORDER BY c.created_at DESC LIMIT :limit
      SQL
      "gift_cards_you_bought" => <<~SQL,
        SELECT g.created_at AS bought_at, m.name AS shop, c.value AS amount, c.currency, g.to_name AS bought_for, g.to_email AS sent_to,
               g.from_name AS name_on_it, g.message
          FROM gifts.cards AS g JOIN prepaid.credits AS c ON c.id = g.credit_id JOIN onboarding.merchants AS m ON m.id = g.merchant_id
         WHERE g.buyer_id = :id ORDER BY g.created_at DESC LIMIT :limit
      SQL
      "subscriptions" => <<~SQL,
        SELECT s.created_at AS joined_at, m.name AS shop, p.name AS plan, p.amount, p.currency, lower(s.status) AS status,
               lower(s.method) AS paid_with, s.period_end AS paid_until, s.canceled_at AS ended_at
          FROM subscriptions.subscriptions AS s JOIN subscriptions.plans AS p ON p.id = s.plan_id
          JOIN onboarding.merchants AS m ON m.id = s.merchant_id
         WHERE s.buyer_id = :id ORDER BY s.created_at DESC LIMIT :limit
      SQL
      "uses_of_your_passes" => <<~SQL,
        SELECT u.used_at AS at, m.name AS shop, p.name AS plan, u.undone_at AS taken_back_at
          FROM subscriptions.uses AS u JOIN subscriptions.subscriptions AS s ON s.id = u.subscription_id
          JOIN subscriptions.plans AS p ON p.id = s.plan_id JOIN onboarding.merchants AS m ON m.id = u.merchant_id
         WHERE s.buyer_id = :id ORDER BY u.used_at DESC LIMIT :limit
      SQL
      "savings_pots" => <<~SQL,
        SELECT p.created_at AS opened_at, p.name, b.amount, p.currency, p.goal, p.target_on::STRING AS wanted_by, p.closed_at
          FROM wallet.pots AS p JOIN wallet.wallets AS w ON w.id = p.wallet_id
          JOIN ledger.balances AS b ON b.ledger_account_id = p.ledger_account_id
         WHERE w.owner_id = :id ORDER BY p.created_at DESC LIMIT :limit
      SQL
      "savings_moves" => <<~SQL,
        SELECT v.created_at AS at, p.name AS pot, v.amount, p.currency, lower(v.kind) AS kind
          FROM wallet.pot_moves AS v JOIN wallet.pots AS p ON p.id = v.pot_id JOIN wallet.wallets AS w ON w.id = p.wallet_id
         WHERE w.owner_id = :id ORDER BY v.created_at DESC LIMIT :limit
      SQL
      "planned_payments" => <<~SQL,
        SELECT s.created_at AS planned_at, IF(s.pot_id IS NULL, b.email, p.name) AS paid_to, s.amount, s.currency, s.note,
               lower(s.every) AS how_often, s.first_on::STRING AS first_on, s.until_on::STRING AS until_on, s.next_on::STRING AS next_on,
               s.time_zone, lower(s.status) AS status
          FROM wallet.schedules AS s JOIN wallet.wallets AS w ON w.id = s.wallet_id LEFT JOIN wallet.pots AS p ON p.id = s.pot_id
          LEFT JOIN wallet.wallets AS o ON o.id = s.to_wallet_id LEFT JOIN identity.buyer_accounts AS b ON b.buyer_id = o.owner_id
         WHERE w.owner_id = :id ORDER BY s.created_at DESC LIMIT :limit
      SQL
      "planned_payments_so_far" => <<~SQL,
        SELECT r.due_on::STRING AS due_on, lower(r.status) AS status, r.amount, s.currency, r.note, r.why
          FROM wallet.schedule_runs AS r JOIN wallet.schedules AS s ON s.id = r.schedule_id JOIN wallet.wallets AS w ON w.id = s.wallet_id
         WHERE w.owner_id = :id ORDER BY r.due_on DESC LIMIT :limit
      SQL
      "budgets" => <<~SQL,
        SELECT b.created_at AS set_at, COALESCE(m.name, 'everything') AS spent_at, b.amount, w.currency
          FROM wallet.budgets AS b JOIN wallet.wallets AS w ON w.id = b.wallet_id
          LEFT JOIN onboarding.merchants AS m ON m.id = b.merchant_id
         WHERE w.owner_id = :id ORDER BY b.created_at DESC LIMIT :limit
      SQL
      "what_you_share_with_shops" => <<~SQL,
        SELECT m.name AS shop, c.shared AS name_and_email, c.messages AS may_write_to_you, c.updated_at AS changed_at
          FROM customers.consents AS c JOIN onboarding.merchants AS m ON m.id = c.merchant_id
         WHERE c.buyer_id = :id ORDER BY c.updated_at DESC LIMIT :limit
      SQL
      "every_answer_you_gave_shops" => <<~SQL,
        SELECT l.created_at AS at, m.name AS shop, l.shared AS name_and_email, l.messages AS may_write_to_you, lower(l.source) AS asked_in
          FROM customers.consent_log AS l JOIN onboarding.merchants AS m ON m.id = l.merchant_id
         WHERE l.buyer_id = :id ORDER BY l.created_at DESC LIMIT :limit
      SQL
      "messages_from_shops" => <<~SQL,
        SELECT s.sent_at AS at, m.name AS shop, c.title, c.body AS text
          FROM customers.messages AS s JOIN customers.campaigns AS c ON c.id = s.campaign_id
          JOIN onboarding.merchants AS m ON m.id = s.merchant_id
         WHERE s.customer_id IN (SELECT id FROM customers.customers WHERE buyer_id = :id) ORDER BY s.sent_at DESC LIMIT :limit
      SQL
      "cards" => <<~SQL,
        SELECT created_at AS added_at, brand, last4, exp_month AS expires_month, exp_year AS expires_year, removed_at
          FROM identity.saved_payment_methods WHERE buyer_id = :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "bank_accounts" => <<~SQL,
        SELECT created_at AS added_at, bank_name, last4, account_type, removed_at
          FROM identity.bank_accounts WHERE buyer_id = :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "passkeys" => <<~SQL,
        SELECT created_at AS added_at, name AS device, last_used_at
          FROM identity.passkeys WHERE buyer_id = :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "browsers_you_signed_in_from" => <<~SQL,
        SELECT first_seen_at, last_seen_at FROM risk.devices WHERE buyer_id = :id ORDER BY last_seen_at DESC LIMIT :limit
      SQL
      "identity_checks" => <<~SQL,
        SELECT created_at AS at, lower(status) AS status FROM identity.verification_checks
         WHERE buyer_id = :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "stops_on_your_account" => <<~SQL,
        SELECT created_at AS at, product, reason, lifted_at FROM identity.buyer_restrictions
         WHERE buyer_id = :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "email_choices" => <<~SQL,
        SELECT category, enabled, updated_at AS changed_at FROM integration.email_preferences
         WHERE owner = 'buyer:' || :id ORDER BY category LIMIT :limit
      SQL
      "notification_choices" => <<~SQL,
        SELECT category, enabled, updated_at AS changed_at FROM integration.push_preferences
         WHERE owner = 'buyer:' || :id ORDER BY category LIMIT :limit
      SQL
      "devices_with_notifications" => <<~SQL,
        SELECT created_at AS added_at, last_seen_at, show_details AS shows_amounts FROM integration.push_subscriptions
         WHERE owner = 'buyer:' || :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "emails_we_sent" => <<~SQL,
        SELECT created_at AS at, template AS kind, lower(status) AS status FROM integration.emails
         WHERE owner = 'buyer:' || :id ORDER BY created_at DESC LIMIT :limit
      SQL
      "when_our_staff_opened_your_account" => <<~SQL
        SELECT occurred_at AS at FROM audit.events
         WHERE target = 'buyer:' || :id AND action = 'customer.opened' ORDER BY occurred_at DESC LIMIT :limit
      SQL
    }.freeze
  end
end
