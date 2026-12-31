# frozen_string_literal: true

require "json"
require "time"

module Risk
  # What Flink saw across everybody's payments (python/fraud_watch): people,
  # networks and moments that a single check would find harmless. A finding
  # holds for a while and only ever adds points to a check, so without Flink
  # everything goes on as it did.
  module Findings
    TABLE = Sequel[:risk][:findings]
    KINDS = %w[buyer address guests].freeze
    # Patterns that are about a person, whether they send or receive.
    PEOPLE = %w[passed_along card_money_moved takeover_spree].freeze
    # How old what checks go by may be, in seconds. They read it together, not once each.
    REFRESH = 1
    MOST = 5_000
    # During a wave of stolen cards strangers may still pay amounts well above what is being tried out.
    TRIED = 2

    # A message that is not a finding.
    class Unreadable < StandardError; end

    Found = Data.define(:pattern, :kind, :value, :first_at, :seen_at, :expires_at, :evidence) do
      def self.parse(json)
        row = JSON.parse(json)
        times = %w[first_at seen_at expires_at].to_h { [it.to_sym, Time.at(Rational(Integer(row.fetch(it)), 1000)).utc] }
        found = new(pattern: row.fetch("pattern"), kind: row.fetch("kind"), value: row.fetch("value"),
                    evidence: row.fetch("evidence"), **times)
        valid = KINDS.include?(found.kind) && found.evidence.is_a?(Hash) && [found.pattern, found.value].all?(String)
        valid ? found : raise(Unreadable, "not a finding")
      rescue JSON::ParserError, KeyError, TypeError, ArgumentError, NoMethodError => e
        raise Unreadable, e.class.name
      end

      def key = [pattern, kind, value]
    end

    @lock = Mutex.new
    @holding = {}
    @read_at = nil

    class << self
      # Writes them down, the latest of each. Returns how many were news.
      def keep(db, findings)
        latest = findings.group_by(&:key).map { |_, same| same.max_by(&:seen_at) }
        return 0 if latest.empty?

        rows = latest.map { it.to_h.merge(evidence: Sequel.cast(JSON.generate(it.evidence), :jsonb)) }
        news = %i[first_at seen_at expires_at evidence].to_h { [it, Sequel[:excluded][it]] }
        db[TABLE].insert_conflict(target: %i[pattern kind value], update: news.merge(received_at: Sequel.function(:now)),
                                  update_where: Sequel[:excluded][:seen_at] > Sequel[:findings][:seen_at])
                 .returning(:pattern).multi_insert_sql(rows.first.keys, rows.map(&:values))
                 .sum { |sql| db.fetch(sql).all.size }
      end

      # What holds for this attempt, as signals. Only what is true is there.
      def about(attempt, holding = current)
        return {} if holding.empty?

        at = attempt.at
        who = [attempt.buyer_id, attempt.counterparty_id].compact
        about = PEOPLE.select { |pattern| who.any? { holds?(holding[[pattern, "buyer", it]], at) } }
        about << "takeover_network" if holds?(holding[["takeover_spree", "address", attempt.address_key]], at)
        about << "testing_wave" if tried_out?(holding[["testing_wave", "guests", attempt.currency]], attempt)
        about.to_h { [it, true] }
      end

      def forget! = @read_at = nil

      private

      def holds?(found, at) = !found.nil? && found[:expires_at] > at

      # At the counter the shop sees who is paying.
      def tried_out?(found, attempt)
        holds?(found, attempt.at) && attempt.guest? && !attempt.at_counter? && attempt.amount <= found[:amount] * TRIED
      end

      # One thread reads; the others go on with what is there. So do all of
      # them when it cannot be read: each finding says itself when it ends.
      def current
        return @holding if (@read_at && now - @read_at < REFRESH) || !@lock.try_lock

        begin
          @read_at = now
          @holding = read
        rescue Sequel::Error => e
          Risk.observer.failed(e)
          @holding
        ensure
          @lock.unlock
        end
      end

      def read
        rows = Db.connection[TABLE].where { expires_at > Sequel.function(:now) }.reverse(:expires_at).limit(MOST)
        rows.select(:pattern, :kind, :value, :expires_at, Sequel.lit("COALESCE((evidence->>'amount')::INT8, 0)").as(:amount))
            .to_h { [it.values_at(:pattern, :kind, :value), it] }
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
