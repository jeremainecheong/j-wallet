# frozen_string_literal: true

require "securerandom"

# Cards a buyer saved to their Stripe Customer, shown next to the wallet
# balance and offered first at checkout. Stripe holds the card; J-Wallet keeps
# the PaymentMethod id and the display details Stripe returned.
#
# Saving runs in the SaveCard workflow (orchestrator): it asks for the
# buyer's Stripe Customer (setup), creates it once with a durable key,
# records it (record_customer), attaches the card in Stripe, then records the
# card here (record).
module SavedPaymentMethods
  TABLE = Sequel[:identity][:saved_payment_methods]
  MAX_CARDS = 10

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end

  module_function

  # What the SaveCard workflow needs before calling Stripe. The customer
  # idempotency key is derived from the buyer, so concurrent or retried saves
  # create one Customer.
  def setup(db, buyer_id:)
    account = BuyerAccounts.find_row!(db, buyer_id)
    { "buyer_id" => account[:buyer_id], "email" => account[:email],
      "stripe_customer_id" => account[:stripe_customer_id].to_s,
      "customer_idempotency_key" => "jwallet-buyer-customer-#{account[:buyer_id]}" }
  end

  # Keeps the first Customer recorded for the buyer and returns it.
  def record_customer(db, buyer_id:, stripe_customer_id:)
    raise InvalidRequest, "stripe_customer_id must start with cus_" unless stripe_customer_id.to_s.start_with?("cus_")

    Jwallet::Shared::Db.transaction(db) do
      account = BuyerAccounts.lock!(db, buyer_id)
      next account[:stripe_customer_id] if account[:stripe_customer_id]

      db[BuyerAccounts::ACCOUNTS].where(buyer_id:).update(stripe_customer_id:)
      stripe_customer_id
    end
  end

  # Records a card Stripe attached to the buyer's Customer. Recording the
  # same PaymentMethod again returns the existing card. The first card
  # becomes the default.
  def record(db, buyer_id:, stripe_payment_method_id:, brand:, last4:, exp_month:, exp_year:)
    validate_card!(stripe_payment_method_id, last4, exp_month, exp_year)
    Jwallet::Shared::Db.transaction(db) do
      account = BuyerAccounts.lock!(db, buyer_id)
      existing = db[TABLE].where(stripe_payment_method_id:).first
      if existing
        raise NotFound, "payment method #{stripe_payment_method_id} not found" unless existing[:buyer_id] == buyer_id

        next to_hash(existing)
      end
      live = active(db, buyer_id)
      raise InvalidRequest, "you can save up to #{MAX_CARDS} cards" if live.count >= MAX_CARDS

      id = SecureRandom.uuid
      db[TABLE].insert(id:, buyer_id:, stripe_payment_method_id:, brand: brand.to_s.downcase, last4:, exp_month:, exp_year:,
                       is_default: live.empty?)
      BuyerAccounts.notify(db, account, "card_added", id, brand: brand.to_s.downcase, last4:)
      to_hash(db[TABLE].where(id:).first)
    end
  end

  def list(db, buyer_id:)
    return [] unless Jwallet::Shared::Ids.uuid?(buyer_id)

    active(db, buyer_id).order(Sequel.desc(:is_default), Sequel.desc(:created_at)).all.map { |row| to_hash(row) }
  end

  # A live card of this buyer, with the buyer's Stripe Customer. Raises
  # NotFound for another buyer's card, so ids cannot be borrowed.
  def find!(db, buyer_id:, id:)
    row = find_row(db, buyer_id, id) or raise NotFound, "payment method #{id} not found"
    to_hash(row).merge("stripe_customer_id" => BuyerAccounts.find_row!(db, buyer_id)[:stripe_customer_id])
  end

  def set_default(db, buyer_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      BuyerAccounts.lock!(db, buyer_id)
      row = find_row(db, buyer_id, id) or raise NotFound, "payment method #{id} not found"
      active(db, buyer_id).exclude(id:).where(is_default: true).update(is_default: false)
      db[TABLE].where(id:).update(is_default: true)
      to_hash(row.merge(is_default: true))
    end
  end

  # Removes the card (the caller detaches it in Stripe). If it was the
  # default, the newest remaining card becomes the default. Removing twice
  # is NotFound.
  def remove(db, buyer_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      account = BuyerAccounts.lock!(db, buyer_id)
      row = find_row(db, buyer_id, id) or raise NotFound, "payment method #{id} not found"
      db[TABLE].where(id:).update(removed_at: Sequel::CURRENT_TIMESTAMP, is_default: false)
      if row[:is_default]
        successor = active(db, buyer_id).order(Sequel.desc(:created_at)).get(:id)
        db[TABLE].where(id: successor).update(is_default: true) if successor
      end
      BuyerAccounts.notify(db, account, "card_removed", id, brand: row[:brand], last4: row[:last4])
      to_hash(row.merge(is_default: false))
    end
  end

  # For packs that start card payments for a buyer (top-ups, split plans):
  # the buyer's Stripe Customer when the PaymentMethod is one of their saved
  # cards, else nil. Ownership is checked, so a card id alone never charges
  # someone else's saved card.
  def customer_for(db, buyer_id:, stripe_payment_method_id:)
    return nil unless Jwallet::Shared::Ids.uuid?(buyer_id) && stripe_payment_method_id

    db[TABLE].join(BuyerAccounts::ACCOUNTS, buyer_id: :buyer_id)
             .where(Sequel[:saved_payment_methods][:buyer_id] => buyer_id, stripe_payment_method_id:, removed_at: nil)
             .get(:stripe_customer_id)
  end

  def active(db, buyer_id) = db[TABLE].where(buyer_id:, removed_at: nil)

  def find_row(db, buyer_id, id)
    return nil unless Jwallet::Shared::Ids.uuid?(id) && Jwallet::Shared::Ids.uuid?(buyer_id)

    active(db, buyer_id).where(id:).first
  end

  def validate_card!(stripe_payment_method_id, last4, exp_month, exp_year)
    raise InvalidRequest, "stripe_payment_method_id must start with pm_" unless stripe_payment_method_id.to_s.start_with?("pm_")
    raise InvalidRequest, "last4 must be four digits" unless last4.to_s.match?(/\A\d{4}\z/)
    raise InvalidRequest, "exp_month must be 1 to 12" unless exp_month.is_a?(Integer) && exp_month.between?(1, 12)
    raise InvalidRequest, "exp_year is invalid" unless exp_year.is_a?(Integer) && exp_year.between?(2000, 2100)
  end

  def to_hash(row)
    { "id" => row[:id], "stripe_payment_method_id" => row[:stripe_payment_method_id], "brand" => row[:brand],
      "last4" => row[:last4], "exp_month" => row[:exp_month], "exp_year" => row[:exp_year],
      "is_default" => row[:is_default], "created_at" => row[:created_at] }
  end

  private_class_method :active, :find_row, :validate_card!, :to_hash
end
