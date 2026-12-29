# frozen_string_literal: true

module Billing
  # Billing accounts and the merchants they cover. An account has the id of
  # its organisation, or of its merchant when there is no organisation, so
  # finding one never needs a mapping and two concurrent opens meet on one row.
  module Accounts
    module_function

    # The account a merchant is billed through, opened on the free plan the
    # first time anyone asks. Opening it does not touch the merchant's rates.
    def for_merchant(db, merchant_id)
      merchant = Merchants.find!(db, merchant_id)
      id = merchant[:organisation_id] || merchant[:id]
      db[ACCOUNTS].where(id:).first || begin
        start(db, id)
        find!(db, id)
      end
    end

    def start(db, id) = db[ACCOUNTS].insert_conflict.insert(id:, plan_id: Catalog.free(db)["id"])

    def find!(db, account_id)
      raise NotFound, "billing account #{account_id} not found" unless Jwallet::Shared::Ids.uuid?(account_id)

      db[ACCOUNTS].where(id: account_id).first or raise NotFound, "billing account #{account_id} not found"
    end

    def lock!(db, account_id)
      Jwallet::Shared::Db.require_transaction!(db)
      db[ACCOUNTS].where(id: account_id).for_update.first or raise NotFound, "billing account #{account_id} not found"
    end

    # The account's merchants, the one that is billed for usage first.
    def merchants(db, account_id)
      db[Merchants::TABLE].where { (organisation_id =~ account_id) | (id =~ account_id) }.all
                          .sort_by { [it[:mode] == billed_mode ? 0 : 1, it[:id]] }
    end

    def merchant_ids(db, account_id) = merchants(db, account_id).map { it[:id] }

    # Tells the rest of J-Wallet about the account. There is no merchant_id,
    # which would send it to the merchant's own webhooks: this is between the
    # customer and us.
    def emit(db, account_id, event_type, **payload)
      billing_merchant_id = merchant_ids(db, account_id).first
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: account_id, event_type:,
                                         payload: { account_id:, billing_merchant_id:, **payload })
    end

    # Only live payments are billed. A deployment that has not opened live
    # payments bills test ones instead, so billing can be tried end to end.
    def billable_merchant_ids(db, account_id)
      merchants(db, account_id).select { it[:organisation_id].nil? || it[:mode] == billed_mode }.map { it[:id] }
    end

    def billed_mode = Merchants.live_mode? ? "LIVE" : "TEST"
    private_class_method :billed_mode
  end
end
