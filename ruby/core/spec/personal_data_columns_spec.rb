# frozen_string_literal: true

# Which columns can name a buyer, and what happens to each when their account
# is deleted. A migration that adds one fails here until someone has decided:
# clear it in PersonalData::Erasure and offer it in PersonalData::Copy, or
# write down why it may stay.
RSpec.describe PersonalData::Erasure, :db do
  let(:suspects) do
    /\A(email|.*_email|recipient|buyer_id|owner_id|requester_id|first_name|last_name|name_tokens|phone|address|note|customer|
        from_name|to_name|customer_name|customer_address|ip|user_agent|endpoint_hash|
        device_key|address_key|card_key|counterparty_id)\z/x
  end

  let(:erased) do
    %w[
      identity.buyer_accounts.email identity.buyer_profiles.buyer_id identity.buyer_profiles.first_name
      identity.buyer_profiles.last_name identity.buyer_profiles.name_tokens identity.buyer_tiers.buyer_id
      identity.passkeys.buyer_id identity.passkey_challenges.buyer_id identity.saved_payment_methods.buyer_id
      identity.sign_in_codes.email identity.verification_checks.buyer_id identity.buyer_restrictions.note
      gifts.cards.from_name gifts.cards.to_name gifts.cards.to_email
      orders.store_orders.buyer_id orders.store_orders.email orders.store_orders.note orders.store_orders.customer
      risk.devices.buyer_id risk.devices.device_key
      integration.push_subscriptions.endpoint_hash customers.customers.buyer_id customers.visits.buyer_id
      customers.consents.buyer_id customers.consent_log.buyer_id customers.messages.buyer_id
      integration.emails.recipient integration.demo_inbox.recipient help_desk.requests.email
      payments.payment_attempts.receipt_email payments.payments.receipt_email
      wallet.asks.note wallet.money_requests.payer_email wallet.request_blocks.email
      wallet.schedules.note wallet.schedule_runs.note
      wallet.request_blocks.requester_id rewards.visits.claim_email
    ]
  end
  let(:only_the_id) do
    %w[
      identity.buyer_accounts.buyer_id identity.bank_accounts.buyer_id identity.buyer_restrictions.buyer_id
      orders.funding_plans.buyer_id payments.payment_attempts.buyer_id payments.payments.buyer_id prepaid.credits.owner_id
      rewards.members.buyer_id wallet.asks.requester_id
      wallet.money_requests.requester_id wallet.wallets.owner_id ledger.ledger_accounts.owner_id personal_data.deletions.buyer_id
      personal_data.kept_identities.buyer_id subscriptions.subscriptions.buyer_id
      orders.discount_uses.buyer_id deals.sales.buyer_id gifts.cards.buyer_id
      risk.assessments.buyer_id risk.assessments.counterparty_id risk.assessments.card_key risk.assessments.address_key
      risk.assessments.device_key risk.reviews.buyer_id risk.reviews.counterparty_id
    ]
  end
  # Invoices are the shop's own records, which the law makes it keep.
  let(:shops_and_staff) do
    %w[
      orders.invoices.customer_name orders.invoices.customer_email orders.invoices.customer_address orders.invoices.note
      orders.invoice_settings.address orders.invoice_settings.note orders.stores.address
      accounts.invites.email accounts.sessions.ip accounts.sessions.user_agent accounts.sign_in_codes.email accounts.users.email
      onboarding.people.first_name onboarding.people.last_name onboarding.people.name_tokens onboarding.people.email
      onboarding.legal_entities.support_email onboarding.restrictions.note onboarding.locations.address recon.exceptions.note
      risk.reviews.note risk.entries.note features.changes.note
      ops.operators.email audit.events.ip
    ]
  end

  # Text for anybody to read: the log's name, its size and a hash.
  let(:signed_text) { %w[ledger_log.checkpoints.note] }

  it "knows every column that can name someone" do
    tables = Sequel[:information_schema][:tables].as(:t)
    columns = db[Sequel[:information_schema][:columns]].join(tables, table_schema: :table_schema, table_name: :table_name)
                                                       .where(table_type: "BASE TABLE")
    columns = columns.select_map([Sequel[:columns][:table_schema], Sequel[:columns][:table_name], :column_name])
    found = columns.select { |*, column| suspects.match?(column) }.map { it.join(".") }
    expect(found).to match_array(erased + only_the_id + shops_and_staff + signed_text)
  end
end
