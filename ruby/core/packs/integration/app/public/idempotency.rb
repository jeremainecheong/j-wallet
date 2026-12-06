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
# A request that raises (invalid input, insufficient funds) rolls back with
# its claim, so it did nothing and the same key may be retried.
module Idempotency
  TABLE = Sequel[:integration][:idempotency_requests]

  # The key was used before with different parameters.
  class KeyReused < StandardError; end

  module_function

  # Must run inside Db.transaction. The block performs the effect and returns
  # a JSON-compatible Hash with string keys, which later replays return as is.
  def run(db, actor:, operation:, key:, params:)
    Jwallet::Shared::Db.require_transaction!(db)
    validate!(actor:, key:)
    fingerprint = fingerprint(params)
    id = { actor:, operation:, idem_key: key }

    claimed = db[TABLE].insert_conflict.returning(:idem_key)
                       .insert(**id, fingerprint: Sequel.blob(fingerprint), status: "IN_PROGRESS")
    return replay(db[TABLE].where(id).first, fingerprint) if claimed.empty?

    response = yield
    db[TABLE].where(id).update(status: "DONE", response: Sequel.cast(JSON.generate(response), :jsonb))
    response
  end

  def fingerprint(params)
    Digest::SHA256.digest(JSON.generate(params.sort_by { |k, _| k.to_s }.to_h))
  end

  def validate!(actor:, key:)
    raise ArgumentError, "idempotency actor is required" if actor.to_s.empty?
    raise ArgumentError, "idempotency key is required" if key.to_s.empty?
    raise ArgumentError, "idempotency key must be at most 255 characters" if key.length > 255
  end

  def replay(row, fingerprint)
    raise KeyReused, "idempotency key was already used with different parameters" unless row[:fingerprint] == fingerprint

    JSON.parse(row[:response])
  end
  private_class_method :validate!, :replay
end
