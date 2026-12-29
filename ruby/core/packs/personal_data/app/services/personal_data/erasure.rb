# frozen_string_literal: true

module PersonalData
  # Takes the person out of an account, in the caller's transaction. What
  # stays is an id with payments: amounts, dates and shops, which name nobody.
  #
  # Every column that can name a buyer is dealt with here or listed in
  # core/spec/personal_data_columns_spec.rb with the reason it is not. That spec fails when a
  # migration adds one that nobody thought of.
  class Erasure
    IDENTITY = Sequel[:identity]
    MAIL = Sequel[:integration]
    WALLET = Sequel[:wallet]

    def initialize(db, account)
      @db = db
      @account = account
      @id = account[:buyer_id]
      @email = account[:email]
    end

    def call
      Jwallet::Shared::Db.require_transaction!(@db)
      keep_identity
      mail
      requests
      ways_to_pay
      plans
      savings
      shops
      browsers
      identity
    end

    private

    def keep_identity
      profile = @db[IDENTITY[:buyer_profiles]].where(buyer_id: @id).first
      names = %i[first_name last_name].map { |name| profile && Copy.name(profile, name) }
      facts = { email: @email, first_name: names[0], last_name: names[1], country: profile&.fetch(:country),
                verified: @db[IDENTITY[:buyer_tiers]].where(buyer_id: @id).get(:tier),
                opened_at: @account[:created_at].iso8601 }.compact
      sealed = Jwallet::Shared::FieldCipher.default.encrypt(JSON.generate(facts), context: "kept_identities.facts:#{@id}")
      @db[KEPT].insert(buyer_id: @id, facts: sealed,
                       erase_after: Sequel.lit("now() + ?::INTERVAL", Cleanup.keep("kept_identities")))
    end

    def mail
      @db[MAIL[:emails]].where(Sequel.|({ owner: "buyer:#{@id}" }, { recipient: @email })).delete
      @db[MAIL[:demo_inbox]].where(recipient: @email).delete
      %i[email_preferences push_preferences push_subscriptions].each { @db[MAIL[it]].where(owner: "buyer:#{@id}").delete }
      @db[Sequel[:help_desk][:requests]].where(email: @email).delete
      theirs = Sequel.|({ buyer_id: @id }, { Sequel.function(:lower, :receipt_email) => @email })
      %i[payment_attempts payments].each do |table|
        @db[Sequel[:payments][table]].where(theirs).exclude(receipt_email: nil).update(receipt_email: nil)
      end
    end

    # The fraud checks stay until they are too old: leaving must not wipe a
    # thief's tracks. They hold this id and hashes.
    def browsers = @db[Sequel[:risk][:devices]].where(buyer_id: @id).delete

    # Money asked of or by them. The other side keeps the amount and loses the address.
    def requests
      now = Sequel::CURRENT_TIMESTAMP
      asked = @db[WALLET[:money_requests]]
      asked.where(requester_id: @id, status: "OPEN").update(status: "CANCELED", resolved_at: now)
      asked.where(payer_email: @email, status: "OPEN").update(status: "DECLINED", resolved_at: now)
      asked.where(payer_email: @email).update(payer_email: gone)
      @db[WALLET[:asks]].where(requester_id: @id).update(note: "")
      [{ email: @email }, { requester_id: @id }].each { @db[WALLET[:request_blocks]].where(it).delete }
    end

    # Top-ups point at the bank account they came from, so its row stays, empty.
    # Finished subscriptions point at the card that paid; their payments say how each was paid.
    def ways_to_pay
      wallets = @db[WALLET[:wallets]].where(owner_id: @id).select(:id)
      @db[WALLET[:auto_topups]].where(wallet_id: wallets).delete
      @db[Sequel[:subscriptions][:subscriptions]].where(buyer_id: @id, status: "CANCELED").exclude(card_id: nil)
                                                 .update(method: "WALLET", card_id: nil)
      @db[IDENTITY[:saved_payment_methods]].where(buyer_id: @id).delete
      removed_at = Sequel.function(:coalesce, :removed_at, Sequel::CURRENT_TIMESTAMP)
      @db[IDENTITY[:bank_accounts]].where(buyer_id: @id).update(bank_name: "", last4: "", fingerprint: "", removed_at:)
    end

    # The pots are empty by now. What someone saves for can say a lot about them.
    def savings
      wallets = @db[WALLET[:wallets]].where(owner_id: @id).select(:id)
      @db[WALLET[:round_ups]].where(wallet_id: wallets).delete
      closed_at = Sequel.function(:coalesce, :closed_at, Sequel::CURRENT_TIMESTAMP)
      @db[WALLET[:pots]].where(wallet_id: wallets).update(name: "Pot", goal: nil, target_on: nil, status: "CLOSED", closed_at:)
    end

    # Plans of others to pay them end too: they name the wallet, not the
    # address, so the money would go on arriving where nobody can use it.
    def plans
      wallets = @db[WALLET[:wallets]].where(owner_id: @id).select(:id)
      theirs = @db[WALLET[:schedules]].where(wallet_id: wallets)
      [theirs, @db[WALLET[:schedules]].where(to_wallet_id: wallets)].each do |plans|
        plans.exclude(status: "ENDED")
             .update(status: "ENDED", next_on: nil, next_at: nil, retry_at: nil, updated_at: Sequel::CURRENT_TIMESTAMP)
      end
      theirs.update(note: "", time_zone: "UTC")
      @db[WALLET[:schedule_runs]].where(schedule_id: theirs.select(:id)).update(note: "")
      @db[WALLET[:budgets]].where(wallet_id: wallets).delete
    end

    # The sweep for expired rewards gives the money set aside back to the shop.
    def shops
      Customers.forget!(@db, buyer_id: @id)
      @db[Sequel[:orders][:store_orders]].where(Sequel.|({ buyer_id: @id }, { email: @email }))
                                         .update(customer: Cleanup::NOBODY, email: nil, note: "")
      theirs = @db[Sequel[:prepaid][:credits]].where(owner_id: @id, kind: "GIFT_CARD").select(:id)
      @db[Sequel[:gifts][:cards]].where(Sequel.|({ buyer_id: @id }, { to_email: @email }, { credit_id: theirs })).update(Cleanup::NO_WORDS)
      @db[Sequel[:rewards][:members]].where(buyer_id: @id).update(expires_at: Sequel::CURRENT_TIMESTAMP)
      @db[Sequel[:rewards][:visits]].where(claim_email: @email).update(claim_email: nil)
    end

    def identity
      %i[passkeys passkey_challenges buyer_tiers].each { @db[IDENTITY[it]].where(buyer_id: @id).delete }
      @db[IDENTITY[:verification_checks]].where(buyer_id: @id).delete
      @db[IDENTITY[:buyer_profiles]].where(buyer_id: @id).delete
      @db[IDENTITY[:buyer_restrictions]].where(buyer_id: @id).update(note: "")
      @db[IDENTITY[:sign_in_codes]].where(email: @email).delete
      now = Sequel::CURRENT_TIMESTAMP
      @db[IDENTITY[:buyer_accounts]].where(buyer_id: @id).update(email: gone, stripe_customer_id: nil, last_sign_in_at: nil,
                                                                 sessions_valid_after: now, deleted_at: now)
    end

    # Mail to this address is never queued.
    def gone = "#{@id}@#{Jwallet::Mailer::Queue::NOBODY}"
  end
end
