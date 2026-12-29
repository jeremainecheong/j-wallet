# frozen_string_literal: true

require "base64"
require "date"
require "time"

# Savings pots. A pot is a ledger account of its own beside the wallet's: money
# in it is the buyer's, does nothing until it is taken back out, and earns no
# interest. It moves only between a pot and the wallet it belongs to.
module Savings
  POTS = Sequel[:wallet][:pots]
  MOVES = Sequel[:wallet][:pot_moves]
  MAX_POTS = 20
  MAX_NAME = 40
  MAX_GOAL_MINOR = 1_000_000_00
  DEFAULT_LIMIT = 20
  MAX_LIMIT = 100
  NEWEST = ["9999-12-31T00:00:00Z", "ffffffff-ffff-ffff-ffff-ffffffffffff"].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  class Closed < StandardError; end
  class TooMany < StandardError; end

  # Final for the key: money must not move after its owner was told it did not.
  REFUSALS = { Ledger::InsufficientFunds => %i[ledger_account_id], Identity::LimitExceeded => %i[code message],
               TooMany => %i[message] }.freeze

  # The wallet's open pots with what each holds, and its round-ups or nil.
  Overview = Data.define(:pots, :total, :currency, :round_ups)

  module_function

  def overview(db, wallet_id:)
    wallet = Wallet.find!(db, wallet_id)
    pots = with_balances(db, db[POTS].where(wallet_id:, status: "OPEN").order(:created_at, :id).all)
    Overview.new(pots:, total: pots.sum { it[:balance] }, currency: wallet[:currency], round_ups: RoundUps.find(db, wallet))
  end

  # The pot, or NotFound for one that is not this wallet's.
  def find!(db, wallet_id:, pot_id:)
    with_balances(db, [row!(db, wallet_id:, pot_id:)]).first
  end

  # [moves, next_cursor], newest first.
  def moves(db, pot_id:, limit: DEFAULT_LIMIT, cursor: nil)
    limit = DEFAULT_LIMIT if limit.to_i.zero?
    raise InvalidRequest, "limit must be between 1 and #{MAX_LIMIT}" unless limit.between?(1, MAX_LIMIT)

    before_at, before_id = cursor.to_s.empty? ? NEWEST : decode(cursor)
    rows = db[MOVES].where(pot_id:).where(Sequel.lit("(created_at, id) < (?::TIMESTAMPTZ, ?::UUID)", before_at, before_id))
                    .reverse(:created_at, :id).limit(limit + 1).all
    [rows.first(limit), rows.size > limit ? encode(rows[limit - 1]) : nil]
  end

  # Opens a pot once per idempotency key, with a first amount if there is one.
  # Returns the pot's id.
  def create(db, actor:, key:, wallet_id:, name:, goal: nil, target_on: nil, first: nil)
    terms = terms(name:, goal:, target_on:)
    params = { wallet_id:, first: first&.amount_minor, **terms, target_on: terms[:target_on]&.iso8601 }
    Idempotency.settle(db, actor:, operation: "savings.create", key:, params:, refusals: REFUSALS) do
      pot_id = Open.new(db).call(wallet_id:, **terms)
      Move.new(db).into(wallet_id:, pot_id:, amount: first) if first&.positive?
      { "pot_id" => pot_id }
    end.fetch("pot_id")
  end

  # A new name, goal or date. A raised goal can be reached again.
  def update(db, wallet_id:, pot_id:, name:, goal: nil, target_on: nil)
    terms = terms(name:, goal:, target_on:)
    Jwallet::Shared::Db.transaction(db) do
      pot = open!(row!(db, wallet_id:, pot_id:, lock: true))
      balance = Ledger.balance(db, pot[:ledger_account_id])
      reached = terms[:goal] && balance >= terms[:goal] ? pot[:goal_reached_at] || Sequel::CURRENT_TIMESTAMP : nil
      db[POTS].where(id: pot_id).update(**terms, goal_reached_at: reached)
    end
  end

  # Moves money into the pot, or with out: true back to the wallet.
  def move(db, actor:, key:, wallet_id:, pot_id:, amount:, out: false)
    raise InvalidRequest, "Enter an amount more than zero" unless amount.positive?

    params = { wallet_id:, pot_id:, amount_minor: amount.amount_minor, currency: amount.currency, out: }
    Idempotency.settle(db, actor:, operation: "savings.move", key:, params:, refusals: REFUSALS) do
      journal_id = Move.new(db).public_send(out ? :out_of : :into, wallet_id:, pot_id:, amount:)
      { "journal_id" => journal_id }
    end
  end

  # The same deposit for another pack's use case (a scheduled one), in that
  # pack's transaction and under its own once-only rule.
  def put_in_within(db, wallet_id:, pot_id:, amount:, kind:)
    Jwallet::Shared::Db.require_transaction!(db)
    Move.new(db).into(wallet_id:, pot_id:, amount:, kind:)
  end

  # Takes everything out and closes the pot. Closing twice is not an error.
  def close(db, actor:, key:, wallet_id:, pot_id:)
    Idempotency.settle(db, actor:, operation: "savings.close", key:, params: { wallet_id:, pot_id: }, refusals: REFUSALS) do
      { "returned_minor" => Move.new(db).close(wallet_id:, pot_id:) }
    end
  end

  def row!(db, wallet_id:, pot_id:, lock: false)
    raise NotFound, "pot not found" unless [wallet_id, pot_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    rows = db[POTS].where(id: pot_id, wallet_id:)
    (lock ? rows.for_update : rows).first or raise NotFound, "pot not found"
  end

  def open!(pot)
    raise Closed, "This pot is closed" unless pot[:status] == "OPEN"

    pot
  end

  def with_balances(db, pots)
    held = Ledger.balances(db, pots.map { it[:ledger_account_id] })
    pots.map { |pot| pot.merge(balance: held.fetch(pot[:ledger_account_id])) }
  end

  def terms(name:, goal:, target_on:)
    name = name.to_s.strip.gsub(/\s+/, " ")
    raise InvalidRequest, "Give the pot a name of up to #{MAX_NAME} characters" unless name.length.between?(1, MAX_NAME)

    goal = nil if goal.to_i.zero?
    raise InvalidRequest, "A goal can be up to $1,000,000" unless goal.nil? || goal.between?(1, MAX_GOAL_MINOR)

    { name:, goal:, target_on: date(target_on) }
  end

  def date(text)
    return if text.to_s.empty?

    date = Date.iso8601(text.to_s)
    # Yesterday is still today somewhere.
    raise InvalidRequest, "Pick a date that is still to come" unless date.between?(Date.today - 1, Date.today.next_year(50))

    date
  rescue Date::Error
    raise InvalidRequest, "The date must look like 2027-06-30"
  end

  def encode(row) = Base64.urlsafe_encode64("#{row[:created_at].utc.iso8601(6)}|#{row[:id]}", padding: false)

  def decode(cursor)
    at, id = Base64.urlsafe_decode64(cursor).split("|", 2)
    raise ArgumentError unless id && Jwallet::Shared::Ids.uuid?(id)

    [Time.iso8601(at).utc.iso8601(6), id]
  rescue ArgumentError
    raise InvalidRequest, "cursor is not valid"
  end
  private_class_method :terms, :date, :encode, :decode
end
