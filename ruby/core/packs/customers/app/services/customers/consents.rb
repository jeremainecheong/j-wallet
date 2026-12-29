# frozen_string_literal: true

module Customers
  # What buyers agreed to. Each answer is also written to a log that is never
  # changed, with the version of the question they saw.
  module Consents
    SOURCES = %w[PAID WALLET EMAIL].freeze
    # Raise this whenever the question customers see says something new.
    # 1: "{shop} will see your first name and email, and can send you a message
    #     by email or notification, at most one a week. Stop any time."
    WORDING = 1

    module_function

    def standing(db, buyer_id:, order_id:)
      merchant = Merchants.find!(db, Orders.find!(db, order_id)[:merchant_id])
      row = uuid?(buyer_id) ? db[CONSENTS].where(merchant_id: merchant[:id], buyer_id:).first : nil
      to_h(merchant, row).merge("can_agree" => account?(db, buyer_id))
    end

    def shops_of(db, buyer_id)
      raise InvalidRequest, "buyer_id must be a UUID" unless uuid?(buyer_id)

      rows = db[CONSENTS].where(buyer_id:, shared: true).reverse(:last_message_at, :updated_at).limit(200).all
      shops = db[Merchants::TABLE].where(id: rows.map { it[:merchant_id] }).as_hash(:id)
      rows.map { |row| to_h(shops.fetch(row[:merchant_id]), row) }
    end

    # merchant_id, or the order the buyer just paid.
    def choose(db, buyer_id:, shared:, messages:, source:, merchant_id: nil, order_id: nil)
      raise InvalidRequest, "source must be one of #{SOURCES.join(', ')}" unless SOURCES.include?(source)
      raise InvalidRequest, "messages need a shared address" if messages && !shared

      merchant = Merchants.find!(db, merchant_id || Orders.find!(db, order_id)[:merchant_id])
      Jwallet::Shared::Db.transaction(db) do
        # A sandbox guest has no address to share.
        raise InvalidRequest, "sign in with your email first" if shared && !account?(db, buyer_id)

        row = db[CONSENTS].insert_conflict(target: %i[merchant_id buyer_id],
                                           update: { shared:, messages:, updated_at: Sequel::CURRENT_TIMESTAMP })
                          .returning.insert(merchant_id: merchant[:id], buyer_id:, shared:, messages:).first
        log(db, row, source)
        to_h(merchant, row)
      end
    end

    def by_code(db, code:, messages:)
      Jwallet::Shared::Db.transaction(db) do
        row = db[CONSENTS].where(stop_code: code.to_s).for_update.first or raise NotFound, "this link does not work any more"
        raise NotFound, "this link does not work any more" if messages && !row[:shared]

        if row[:messages] != messages
          row = db[CONSENTS].where(stop_code: code).returning.update(messages:, updated_at: Sequel::CURRENT_TIMESTAMP).first
          log(db, row, "EMAIL")
        end
        to_h(Merchants.find!(db, row[:merchant_id]), row)
      end
    end

    def to_h(merchant, row)
      { "merchant_id" => merchant[:id], "merchant_name" => merchant[:name], "asked" => !row.nil?,
        "shared" => row ? row[:shared] : false, "messages" => row ? row[:messages] : false,
        "last_message_at" => row && row[:last_message_at] }
    end

    def log(db, row, source)
      db[CONSENT_LOG].insert(source:, wording: WORDING, **row.slice(:merchant_id, :buyer_id, :shared, :messages))
    end

    def account?(db, buyer_id) = uuid?(buyer_id) && !db[BuyerAccounts::ACCOUNTS].where(buyer_id:).empty?
    def uuid?(value) = Jwallet::Shared::Ids.uuid?(value)
    private_class_method :to_h, :log, :account?, :uuid?
  end
end
