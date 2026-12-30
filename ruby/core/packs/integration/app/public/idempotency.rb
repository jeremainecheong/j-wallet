# frozen_string_literal: true

require "digest"
require "json"

# Makes a mutating request take effect once per (actor, operation, key).
#
# The claim on the key and the request's effect commit in the same transaction,
# so a key is either unused or DONE with its stored response: there is no
# window where the effect happened but the record did not. Two concurrent
# requests with the same key serialize on the key's row; the second sees the
# first's committed response and returns it.
#
# A request that raises rolls back with its claim, so it did nothing and the
# same key may be retried. Where a person is told "no" and acts on it, that is
# not enough: an earlier copy of the request, still on its way after a lost
# connection, could go through afterwards. There, use Idempotency.settle, which
# makes a refusal as final as a success.
module Idempotency
  TABLE = Sequel[:integration][:idempotency_requests]

  COLUMNS = { actor: "STRING", operation: "STRING", idem_key: "STRING", fingerprint: "BYTES", status: "STRING",
              response: "JSONB" }.freeze

  # The key was used before with different parameters.
  class KeyReused < StandardError; end

  module_function

  # Runs the request in a transaction of its own and settles its key either
  # way: DONE with the response, or REFUSED with the reason. Every later copy
  # of the request gets that same answer.
  #
  # refusals: the errors that are answers rather than failures, each with the
  # names of the attributes its constructor takes, so a replay can raise it
  # again: { Ledger::InsufficientFunds => %i[ledger_account_id] }. An error's
  # own subclasses count too (Orders::SoldOut is an Orders::NotPayable) and
  # must take the same arguments.
  def settle(db, actor:, operation:, key:, params:, refusals:, &effect)
    request = { actor:, operation:, key:, params: }
    Jwallet::Shared::Db.transaction(db) { run(db, **request, refusals:, &effect) }
  rescue *refusals.keys => e
    raise if refuse(db, e, refusals:, **request)

    # Another copy settled the key in the meantime: its answer stands.
    Jwallet::Shared::Db.transaction(db) { run(db, **request, refusals:, &effect) }
  end

  # Must run inside Db.transaction. The block performs the effect and returns
  # a JSON-compatible Hash with string keys, which later replays return as is.
  def run(db, actor:, operation:, key:, params:, refusals: {})
    Jwallet::Shared::Db.require_transaction!(db)
    validate!(actor:, key:)
    fingerprint = fingerprint(params)
    id = { actor:, operation:, idem_key: key }

    claimed = db[TABLE].insert_conflict.returning(:idem_key)
                       .insert(**id, fingerprint: Sequel.blob(fingerprint), status: "IN_PROGRESS")
    return replayed(db[TABLE].where(id).first, fingerprint, refusals) if claimed.empty?

    response = yield
    db[TABLE].where(id).update(status: "DONE", response: Sequel.cast(JSON.generate(response), :jsonb))
    response
  end

  # The answer a key already has: its response, its refusal raised again, or nil
  # when it was never settled. Changes nothing.
  def answer_to(db, actor:, operation:, key:, params:, refusals: {})
    row = db[TABLE].where(actor:, operation:, idem_key: key).first
    row && replay(row, params:, refusals:)
  end

  # The answers some requests to one operation already have, for a caller that
  # carries out many in one transaction: a Bulk::Reading of {[actor, key] =>
  # row}, to give to replay. ids: [[actor, key], ...].
  def settled(db, operation:, ids:)
    Jwallet::Shared::Db.require_transaction!(db)
    asked = Jwallet::Shared::Bulk.rows_sql(db, %w[STRING STRING], ids)
    sql = "SELECT i.* FROM #{asked} INNER LOOKUP JOIN integration.idempotency_requests AS i " \
          "ON i.actor = v.c0 AND i.operation = #{db.literal(operation)} AND i.idem_key = v.c1"
    Jwallet::Shared::Bulk::Reading.of(sql) { |rows| rows.to_h { [it.values_at(:actor, :idem_key), it] } }
  end

  # The INSERT that settles many new requests to one operation together with
  # their effects. answers: [{actor:, key:, params:, response:} or, for one
  # that was refused, {actor:, key:, params:, error:}, ...]. A key somebody else
  # settled since makes the statement fail, and nothing of it happens: run the
  # transaction again, and settled will have the answer.
  def settle_all_sql(db, operation:, answers:, refusals: {})
    rows = answers.map do |answer|
      status = answer[:error] ? "REFUSED" : "DONE"
      response = answer[:error] ? refusal(answer[:error], refusals) : answer.fetch(:response)
      [answer[:actor], operation, answer[:key], "\\x#{fingerprint(answer[:params]).unpack1('H*')}", status,
       JSON.generate(response)]
    end
    Jwallet::Shared::Bulk.insert_sql(db, TABLE, COLUMNS, rows)
  end

  # The error is an answer (see settle), rather than a failure.
  def refusal?(error, refusals) = refusals.keys.any? { error.is_a?(it) }

  # The stored answer to the same request: returns the response or raises the refusal.
  def replay(row, params:, refusals: {}) = replayed(row, fingerprint(params), refusals)

  def fingerprint(params)
    Digest::SHA256.digest(JSON.generate(params.sort_by { |k, _| k.to_s }.to_h))
  end

  def validate!(actor:, key:)
    raise ArgumentError, "idempotency actor is required" if actor.to_s.empty?
    raise ArgumentError, "idempotency key is required" if key.to_s.empty?
    raise ArgumentError, "idempotency key must be at most 255 characters" if key.length > 255
  end

  def replayed(row, fingerprint, refusals)
    raise KeyReused, "idempotency key was already used with different parameters" unless row[:fingerprint] == fingerprint

    response = JSON.parse(row[:response])
    return response unless row[:status] == "REFUSED"

    known = refusals.keys.flat_map { [it, *it.subclasses] }
    error = known.find { it.name == response["error"] } or raise KeyReused, "idempotency key was refused before"
    raise error.new(*response["arguments"])
  end

  # Records the refusal under the key. False when the key is already settled,
  # by this very refusal being replayed or by another copy of the request.
  def refuse(db, error, refusals:, actor:, operation:, key:, params:)
    response = refusal(error, refusals)
    row = { actor:, operation:, idem_key: key, fingerprint: Sequel.blob(fingerprint(params)), status: "REFUSED",
            response: Sequel.cast(JSON.generate(response), :jsonb) }
    inserted = Jwallet::Shared::Db.retrying(db) { db[TABLE].insert_conflict.returning(:idem_key).insert(**row) }
    inserted.any?
  end

  def refusal(error, refusals)
    attributes = refusals.fetch(error.class) { refusals.find { |listed, _| error.is_a?(listed) }.last }
    { "error" => error.class.name, "arguments" => attributes.map { error.public_send(it) } }
  end
  private_class_method :validate!, :replayed, :refuse, :refusal
end
