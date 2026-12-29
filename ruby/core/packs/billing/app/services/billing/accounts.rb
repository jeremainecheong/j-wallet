# frozen_string_literal: true

module Billing
  # Billing accounts and the merchants they cover.
  module Accounts
    module_function

    # The account a merchant is billed through, opened on the free plan the
    # first time anyone asks. Opening it does not touch the merchant's rates.
    def for_merchant(db, merchant_id)
      find_for(db, merchant_id) || begin
        Merchants.find!(db, merchant_id)
        db.in_transaction? ? open(db, merchant_id) : Jwallet::Shared::Db.transaction(db) { open(db, merchant_id) }
        find_for(db, merchant_id)
      end
    end

    def find!(db, account_id)
      raise NotFound, "billing account #{account_id} not found" unless Jwallet::Shared::Ids.uuid?(account_id)

      db[ACCOUNTS].where(id: account_id).first or raise NotFound, "billing account #{account_id} not found"
    end

    def lock!(db, account_id)
      Jwallet::Shared::Db.require_transaction!(db)
      db[ACCOUNTS].where(id: account_id).for_update.first or raise NotFound, "billing account #{account_id} not found"
    end

    def merchant_ids(db, account_id) = db[ACCOUNT_MERCHANTS].where(account_id:).order(:merchant_id).select_map(:merchant_id)

    def billable_merchant_ids(db, account_id)
      db[ACCOUNT_MERCHANTS].where(account_id:, billable: true).order(:merchant_id).select_map(:merchant_id)
    end

    def find_for(db, merchant_id)
      return unless Jwallet::Shared::Ids.uuid?(merchant_id)

      db[ACCOUNTS].where(id: db[ACCOUNT_MERCHANTS].where(merchant_id:).select(:account_id)).first
    end

    # Without an organisation a merchant is its own customer, so the account
    # takes the merchant's id: two concurrent opens then meet on one row.
    def open(db, merchant_id)
      db[ACCOUNTS].insert_conflict.insert(id: merchant_id, plan_id: Catalog.free(db)["id"])
      db[ACCOUNT_MERCHANTS].insert_conflict.insert(merchant_id:, account_id: merchant_id)
    end
    private_class_method :find_for, :open
  end
end
