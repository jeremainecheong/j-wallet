# frozen_string_literal: true

require "securerandom"

# Asking people for money, and splitting a bill between several.
#
# An ask is what one buyer made; it holds one request per person asked.
# People are named by email address, so asking someone without an account
# works the same (and never reveals which of the two they are): the request
# is waiting when they first sign in.
#
# Money only moves in Pay, as an ordinary wallet transfer with its usual
# limits, in the same transaction that marks the request PAID. A request is
# locked before any wallet, so the order of locks is request, wallets,
# ledger balances.
module MoneyRequests
  ASKS = Sequel[:wallet][:asks]
  REQUESTS = Sequel[:wallet][:money_requests]
  BLOCKS = Sequel[:wallet][:request_blocks]
  EVENTS_TOPIC = "jwallet.ledger.v1"

  EXPIRE_DAYS = 14
  MAX_PEOPLE = 20
  # What one buyer may send out, so nobody can use us to pester strangers.
  MAX_PER_DAY = 60
  MAX_OPEN_PER_PERSON = 5
  MAX_REMINDERS = 3
  REMIND_AFTER = 24 * 60 * 60

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # Already paid, declined, taken back or expired.
  class Closed < StandardError; end
  class ReminderTooSoon < StandardError; end
  class TooMany < StandardError; end

  module_function

  # Asks for shares ([{email:, amount_minor:}]) of total. own_share is what
  # the asker covers; everything must add up to the last cent. Returns the
  # ask's id, once per idempotency key.
  def create(db, actor:, key:, requester_id:, total:, shares:, own_share: 0, note: "", order_id: nil)
    Create.new(db).call(actor:, key:, requester_id:, total:, shares:, own_share:, note:, order_id:)
  end

  # Pays a request from the buyer's wallet. Returns {"transfer_id" => ...},
  # the first one's if it was already paid.
  def pay(db, actor:, key:, request_id:, buyer_id:)
    Pay.new(db).call(actor:, key:, request_id:, buyer_id:)
  end

  # Says no. With block, that person's other open requests are declined too,
  # and later ones are never shown or mailed.
  def decline(db, request_id:, block: false)
    Jwallet::Shared::Db.transaction(db) do
      request = lock!(db, request_id)
      closed!(request) unless %w[OPEN DECLINED].include?(state(request))
      resolve(db, { id: request[:id] }, "DECLINED")
      publish(db, "wallet.request.declined", request) if request[:status] == "OPEN"
      block!(db, request) if block
    end
  end

  # Emails the person again. Sending twice within a minute is one reminder,
  # so a retry after a lost answer is safe.
  def remind(db, request_id:, requester_id:)
    Jwallet::Shared::Db.transaction(db) do
      request = lock!(db, request_id)
      raise NotFound, "request not found" unless request[:requester_id] == requester_id

      closed!(request) unless state(request) == "OPEN"
      next request[:ask_id] if request[:reminded_at] && request[:now] - request[:reminded_at] < 60

      may_remind!(request)
      db[REQUESTS].where(id: request[:id]).update(reminders: Sequel[:reminders] + 1, reminded_at: Sequel.function(:now))
      publish(db, "wallet.request.reminded", request, reminder: request[:reminders] + 1)
      request[:ask_id]
    end
  end

  # The asker takes back open requests of an ask (all of them, or one), or
  # marks them paid another way. Requests already answered stay as they are.
  def close(db, requester_id:, ask_id:, request_id: nil, settled: false)
    ids = [requester_id, ask_id, request_id].compact
    raise NotFound, "request not found" unless ids.all? { |id| Jwallet::Shared::Ids.uuid?(id) }

    Jwallet::Shared::Db.transaction(db) do
      raise NotFound, "request not found" if db[ASKS].where(id: ask_id, requester_id:).empty?

      which = { ask_id:, id: request_id }.compact
      # Lock in one order, so closing never crosses a payment of the same bill.
      db[REQUESTS].where(which).order(:id).for_update.select_map(:id)
      resolve(db, which, settled ? "SETTLED" : "CANCELED")
    end
    ask_id
  end

  # Reads. See View for what they return.
  def ask!(db, ask_id) = View.new(db).ask!(ask_id)
  def asks(db, requester_id:, limit: 0, cursor: nil) = View.new(db).asks(requester_id:, limit:, cursor:)
  def incoming(db, buyer_id:) = View.new(db).incoming(buyer_id)
  def find!(db, request_id, viewer_id: nil) = View.new(db).request!(request_id, viewer_id:)
  def blocked(db, buyer_id:) = View.new(db).blocked(buyer_id)

  def unblock(db, buyer_id:, requester_id:)
    raise NotFound, "buyer not found" unless Jwallet::Shared::Ids.uuid?(requester_id)

    email = BuyerAccounts.find!(db, buyer_id).fetch("email")
    db[BLOCKS].where(email:, requester_id:).delete
  end

  # The request's row, locked, with the database's time as :now.
  def lock!(db, request_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "request not found" unless Jwallet::Shared::Ids.uuid?(request_id)

    db[REQUESTS].where(id: request_id).select_append(Sequel.function(:now).as(:now)).for_update.first or
      raise NotFound, "request not found"
  end

  # What people see: an open request past its date has expired. row needs :now.
  def state(row)
    row[:status] == "OPEN" && row[:expires_at] <= row[:now] ? "EXPIRED" : row[:status]
  end

  CLOSED_BECAUSE = { "PAID" => "This request is already paid", "DECLINED" => "This request was declined",
                     "CANCELED" => "This request was taken back", "SETTLED" => "This request was paid another way",
                     "EXPIRED" => "This request has expired" }.freeze

  def closed!(row) = raise(Closed, CLOSED_BECAUSE.fetch(state(row)))

  # When the asker may next remind this person; nil when they no longer can.
  def remind_from(row)
    return if state(row) != "OPEN" || row[:reminders] >= MAX_REMINDERS

    from = (row[:reminded_at] || row[:created_at]) + REMIND_AFTER
    from if from < row[:expires_at]
  end

  def may_remind!(row)
    from = remind_from(row) or raise ReminderTooSoon, "You have sent all the reminders for this request"
    raise ReminderTooSoon, "You can send one reminder a day" if from > row[:now]
  end

  def resolve(db, which, status)
    db[REQUESTS].where(which).where(status: "OPEN").update(status:, resolved_at: Sequel.function(:now))
  end

  def block!(db, request)
    pair = { requester_id: request[:requester_id] }
    db[BLOCKS].insert_conflict.insert(email: request[:payer_email], **pair)
    resolve(db, { payer_email: request[:payer_email], **pair }, "DECLINED")
  end

  # The mailer reads the rest, so an event names only the request.
  def publish(db, event_type, request, **extra)
    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: request[:id], event_type:,
                                       payload: { request_id: request[:id], ask_id: request[:ask_id], **extra })
  end
  private_class_method :may_remind!, :resolve, :block!
end
