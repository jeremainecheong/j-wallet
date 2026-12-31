# frozen_string_literal: true

require "json"

module Placement
  # Hands a shop over from the cluster it lives on to its copy. Payments that
  # arrive meanwhile wait (Route), and nothing is refused.
  #
  #   close   the old side stops; payments under way finish first
  #   drain   the copy gets the last changes
  #   check   every account of the shop holds the same on both sides
  #   open    the new side starts
  #
  # If anything goes wrong before the last step, or it takes longer than
  # BUDGET, the old side opens again and nothing has happened.
  class Switch
    BUDGET = 1.2 # seconds
    TABLE = Sequel[:placement][:switches]
    Result = Data.define(:done, :closed_ms, :steps, :reason) do
      def switched? = done
    end

    # step: called with each step's name before it is taken. The drills stop the process there.
    def initialize(home, merchant_id, from:, to:, follower:, step: ->(_name) {})
      @home = home
      @merchant_id = merchant_id
      @from = from
      @to = to
      @follower = follower
      @step = step
      @gate = Gate.new(home, merchant_id, clusters: [from, to])
      @steps = {}
    end

    def call
      version = @gate.next_version(@from, @to)
      @started = now
      reason = attempt(version)
      # Undoing finds the new side open if it did open and only the answer was lost.
      done = reason.nil? || @gate.undo == @to.name
      @step.call("record")
      Result.new(done:, closed_ms: ms(now - @started), steps: @steps, reason: done ? nil : reason).tap { record(it) }
    end

    private

    # Returns nil, or what went wrong.
    def attempt(version)
      moment = timed("close") { @gate.close(@from, to: @to, version:) }
      timed("drain") { @follower.wait_for(moment, BUDGET - (now - @started)) } or return "the copy did not catch up in time"
      apart = timed("check") { different_balances } and return "the two sides hold different amounts: #{apart}"
      timed("open") { @gate.open(@to, version:) }
      nil
    rescue Gate::Refused, Sequel::Error, Jwallet::Shared::Db::RetriesExhausted => e
      "#{e.class}: #{e.message.lines.first&.strip}"
    end

    # What differs, as {[purpose, currency] => [on one, on the other]}, or nil.
    def different_balances
      from, to = [@from, @to].map { |side| Thread.new { Audit.balances(side.db, @merchant_id) } }.map(&:value)
      (from.keys | to.keys).to_h { [it, [from[it], to[it]]] }.reject { |_, (one, other)| one == other } unless from == to
    end

    def timed(name)
      @step.call(name)
      before = now
      yield
    ensure
      @steps[name] = ms(now - before) if before
    end

    def record(result)
      @home[TABLE].insert(merchant_id: @merchant_id, from_cluster: @from.name, to_cluster: @to.name,
                          outcome: result.done ? "SWITCHED" : "UNDONE", closed_ms: result.closed_ms.round,
                          detail: Sequel.cast(JSON.generate({ steps: @steps, reason: result.reason }.compact), :jsonb))
    end

    def ms(seconds) = (seconds * 1000).round(1)
    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
