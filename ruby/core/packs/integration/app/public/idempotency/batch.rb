# frozen_string_literal: true

module Idempotency
  # What Idempotency.settle does for one request, for many requests to one
  # operation in one transaction: each gets its own answer, and one that is
  # refused leaves the others alone.
  #
  #   batch = Idempotency::Batch.new(db, operation:, requests:, refusals:, errors:)
  #   batch.replay(rows)                 # rows: what batch.reading read
  #   batch.open.each { |request| batch.answer(request) { carry_out(request) } }
  #   db.run(batch.settle_sql)           # together with the effects
  #   batch.answers                      # {request => response or error}
  #
  # A request has an id ([actor, key]) and params. No two may have the same id.
  # Belongs inside the transaction's block, which may run again.
  class Batch
    attr_reader :answers

    # A request this can take. Strange input gets its error by itself, where it can harm nobody.
    def self.takes?(request)
      request.id.none? { it.to_s.empty? || !it.valid_encoding? || it.include?("\0") } && request.id.last.length <= 255
    end

    # refusals: as for settle. errors: what else is an answer for one request;
    # anything not listed is about the whole batch and raised.
    def initialize(db, operation:, requests:, refusals:, errors:)
      Jwallet::Shared::Db.require_transaction!(db)
      @db = db
      @operation = operation
      @requests = requests
      @refusals = refusals
      @errors = [*refusals.keys, *errors]
      @answers = {}
      @final = []
    end

    # A Bulk::Reading of the answers there are already.
    def reading = Idempotency.settled(@db, operation: @operation, ids: @requests.map(&:id))

    def replay(rows)
      @requests.each do |request|
        row = rows[request.id] or next
        @answers[request] = begin
          Idempotency.replay(row, params: request.params, refusals: @refusals)
        rescue KeyReused, *@errors => e
          e
        end
      end
    end

    # The requests without an answer.
    def open = @requests.reject { @answers.key?(it) }

    # Leaves the request out: its key stays unused.
    def leave(request, answer) = @answers[request] = answer

    # The block returns the response. An error that is no refusal leaves the
    # key unused, as it does for a request by itself.
    def answer(request)
      @answers[request] = yield
      @final << request
    rescue *@errors => e
      @answers[request] = e
      @final << request if Idempotency.refusal?(e, @refusals)
    end

    # The INSERT that makes the new answers final, nil when there are none.
    # A key somebody else settled since makes it fail.
    def settle_sql
      return if @final.empty?

      Idempotency.settle_all_sql(@db, operation: @operation, refusals: @refusals, answers: @final.map do |request|
        actor, key = request.id
        answer = @answers[request]
        { actor:, key:, params: request.params, **(answer.is_a?(Exception) ? { error: answer } : { response: answer }) }
      end)
    end
  end
end
