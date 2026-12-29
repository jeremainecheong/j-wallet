# frozen_string_literal: true

# Customers of a shop: how often they come, what they spend, when they were
# last in, and messages to those who agreed to get them.
#
# The rules, in one place:
# - A customer is someone who paid while signed in. Card payments without an
#   account belong to nobody.
# - A shop sees visits and spending of every customer, under a code. Name and
#   email appear once the customer agreed, and go away when they take it back.
# - A shop can write only to customers who agreed to messages, at most once a
#   week each, whatever it presses.
# - Stopping takes one tap and works at once, also for messages being sent.
# - A visit fully refunded does not count, and money that went back is not
#   spending.
# - Sales "follow" a message when the customer pays within 14 days of it. That
#   is all we claim: some of them would have come anyway.
module Customers
  SHOPS = Sequel[:customers][:shops]
  PEOPLE = Sequel[:customers][:customers]
  VISITS = Sequel[:customers][:visits]
  CONSENTS = Sequel[:customers][:consents]
  CONSENT_LOG = Sequel[:customers][:consent_log]
  NOTES = Sequel[:customers][:notes]
  CAMPAIGNS = Sequel[:customers][:campaigns]
  MESSAGES = Sequel[:customers][:messages]

  LAPSED_DAYS = 45
  FOLLOW_DAYS = 14
  # The least time between two messages from one shop to one customer.
  REST_DAYS = 7
  MAX_NOTE = 500

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end

  # Nobody can get this message. code says why.
  class NotSendable < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # ---- For the shop ------------------------------------------------------

  # Brings a shop's figures up to date with its orders. Returns whether they are.
  def sync(db, merchant_id:) = Sync.new(db, merchant_id).call

  # A page of customers with the counts per group. See Directory.
  def list(db, merchant_id:, contacts: true, **) = Directory.new(db, merchant_id, contacts:).page(**)

  # One customer with visits, notes and messages.
  def find(db, merchant_id:, customer_id:, contacts: true) = Directory.new(db, merchant_id, contacts:).person(customer_id)

  def set_lapsed_days(db, merchant_id:, days:)
    raise InvalidRequest, "lapsed_days must be between 7 and 365" unless days.is_a?(Integer) && days.between?(7, 365)

    Merchants.find!(db, merchant_id)
    db[SHOPS].insert_conflict(target: :merchant_id, update: { lapsed_days: days }).insert(merchant_id:, lapsed_days: days)
  end

  def lapsed_days(db, merchant_id) = db[SHOPS].where(merchant_id:).get(:lapsed_days) || LAPSED_DAYS

  def add_note(db, merchant_id:, customer_id:, written_by:, body:)
    body = Text.clean(body)
    raise InvalidRequest, "a note must be 1 to #{MAX_NOTE} characters" unless body.length.between?(1, MAX_NOTE)
    raise InvalidRequest, "written_by must be a UUID" unless Jwallet::Shared::Ids.uuid?(written_by)

    db[NOTES].returning.insert(customer_id: Directory.new(db, merchant_id).row!(customer_id)[:id], body:, written_by:).first
  end

  def remove_note(db, merchant_id:, note_id:)
    raise NotFound, "note #{note_id} not found" unless [merchant_id, note_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    own = db[PEOPLE].where(merchant_id:).select(:id)
    db[NOTES].where(id: note_id, customer_id: own).delete == 1 or raise NotFound, "note #{note_id} not found"
  end

  # Writes to a group or one person, once per key. Returns the campaign's id.
  def send_message(db, **) = Campaigns.send_once(db, **)

  # Starts, rewrites or stops a message that goes out by itself.
  def set_automatic(db, **) = Campaigns.set_automatic(db, **)
  def stop_automatic(db, merchant_id:, audience:) = Campaigns.stop_automatic(db, merchant_id:, audience:)

  # Whether first-time customers come back, and since when. See Newcomers.
  def newcomers(db, merchant_id) = Newcomers.new(db, Merchants.find!(db, merchant_id)).call

  # What was sent and what followed, newest first, with who can be reached now.
  def campaigns(db, merchant_id) = Results.new(db, merchant_id).call

  # Sends what is due at the next shop after this one. Returns
  # {sent:, next_merchant_id:}, nil when that was the last shop.
  def run(db, after: nil) = Rounds.new(db).call(after)

  # ---- For the customer --------------------------------------------------

  # Where a buyer stands with the shop behind an order: {"merchant_id",
  # "merchant_name", "asked", "shared", "messages"}.
  def standing(db, buyer_id:, order_id:) = Consents.standing(db, buyer_id:, order_id:)

  # The shops a buyer agreed to share with, latest message first.
  def shops_of(db, buyer_id) = Consents.shops_of(db, buyer_id)

  # The buyer's answer: share who they are, and get messages, or not.
  def choose(db, **) = Consents.choose(db, **)

  # The link in a message: stops (or starts again) that shop's messages.
  # Returns the shop's name.
  def answer_by_code(db, code:, messages:) = Consents.by_code(db, code:, messages:)

  # Removes everything kept about a buyer at every shop, for account deletion.
  # Visits come back only if the buyer's orders still name them.
  def forget!(db, buyer_id:)
    Jwallet::Shared::Db.require_transaction!(db)
    [CONSENTS, CONSENT_LOG, VISITS, PEOPLE].each { db[it].where(buyer_id:).delete }
  end
end
