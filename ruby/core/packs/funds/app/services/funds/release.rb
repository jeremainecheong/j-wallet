# frozen_string_literal: true

require "securerandom"

module Funds
  # Releases a merchant's pending funds to available in one journal, keeping
  # the merchant's rolling reserve. Runs inside the caller's Db.transaction.
  #
  # A release claims every unreleased posting on the pending account made at
  # or before as_of (payments, refunds, holds taken from pending), so the
  # release and anything paid out of it can be traced back to the payments
  # behind it through funds.release_items. The release's own debit of pending
  # is claimed too, so it is never released again.
  class Release
    SLACK = 3_600

    def initialize(db)
      @db = db
    end

    def call(merchant_id:, currency:, as_of:)
      Jwallet::Shared::Db.require_transaction!(@db)
      Merchants.lock_here!(@db, merchant_id)
      @merchant_id = merchant_id
      @currency = currency
      @pending = Funds.merchant_account_id(@db, merchant_id, :pending, currency) or return nil
      items = unreleased(as_of)
      net = items.sum(&:last)
      return nil unless net.positive?

      release(net, items.map(&:first))
    end

    private

    def release(net, posting_ids)
      release_id = SecureRandom.uuid
      policy = @db[RESERVE_POLICIES].where(merchant_id: @merchant_id).first
      reserved = policy ? Funds.reserve_for(net, policy[:reserve_bps]) : 0
      journal_id = post(release_id, net, reserved)
      @db[RELEASES].insert(id: release_id, merchant_id: @merchant_id, amount: net, reserved:, currency: @currency, journal_id:)
      claimed = posting_ids + [@db[Ledger::POSTINGS].where(journal_id:, ledger_account_id: @pending).get(:id)]
      @db[RELEASE_ITEMS].import(%i[posting_id release_id], claimed.map { |posting_id| [posting_id, release_id] })
      hold_id = reserve(release_id, reserved, journal_id, policy[:reserve_days]) if reserved.positive?
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: release_id, event_type: "funds.released",
                                          payload: { release_id:, merchant_id: @merchant_id, amount_minor: net,
                                                     reserved_minor: reserved, currency: @currency })
      { "release_id" => release_id, "journal_id" => journal_id, "amount_minor" => net, "reserved_minor" => reserved,
        "hold_id" => hold_id }
    end

    # [[posting_id, amount], ...] not yet claimed by a release.
    def unreleased(as_of)
      recent = @db[Ledger::POSTINGS].where(ledger_account_id: @pending).where { created_at <= as_of }
      since = done_until
      recent = recent.where { created_at > since } if since
      recent.exclude(id: @db[RELEASE_ITEMS].select(:posting_id)).select_map(%i[id amount])
    end

    # Everything up to the newest posting of the last release is released, so a shop's whole past is not read
    # again every day. Except a posting that was being written just then: it is dated from the start of its
    # transaction, and those are far shorter than SLACK.
    def done_until
      last = @db[RELEASES].where(merchant_id: @merchant_id, currency: @currency).reverse(:created_at).first or return
      items = @db[RELEASE_ITEMS].where(release_id: last[:id]).select(:posting_id)
      newest = @db[Ledger::POSTINGS].where(id: items).exclude(journal_id: last[:journal_id]).max(:created_at)
      newest && (newest - SLACK)
    end

    def post(release_id, net, reserved)
      entries = [
        [@pending, -net],
        [Funds.merchant_account(@db, @merchant_id, :available, @currency), net - reserved],
        [Funds.merchant_account(@db, @merchant_id, :reserve, @currency), reserved]
      ].reject { |_, amount| amount.zero? }
      Ledger.post(@db, kind: "funds_release", reference_type: "funds.release", reference_id: release_id, currency: @currency,
                       entries:)
    end

    # The rolling reserve is a RESERVE hold placed by the release journal
    # itself; releasing it later moves it to available.
    def reserve(release_id, reserved, journal_id, days)
      hold_id = SecureRandom.uuid
      @db[HOLDS].insert(id: hold_id, merchant_id: @merchant_id, kind: "RESERVE", amount: reserved, currency: @currency,
                        reason: "rolling reserve", reference_type: "funds.release", reference_id: release_id,
                        from_available: reserved, from_pending: 0, place_journal_id: journal_id,
                        release_after: Sequel.lit("now() + ?::INTERVAL", "#{days} days"))
      hold_id
    end
  end
end
