# frozen_string_literal: true

require "securerandom"

module Risk
  class Replay
    # Stands in for the database during a replay: remembers each check and
    # shows the next one what Store would have. Same windows, same limits.
    class Memory
      # One check, ready to be seen by later ones: as it looked until somebody
      # disputed it, and since.
      Kept = Data.define(:attempt, :before, :since, :disputed_at) do
        def self.of(attempt, verdict, outcome:, disputed_at:, **)
          about = attempt.to_h.slice(:operation, :amount, :buyer_id, :counterparty_id, :card_key, :device_key, :sale_id)
          past = Past.new(**about, action: verdict.action, outcome:, seconds: attempt.at.to_f, **)
          new(attempt:, before: past, since: past.with(outcome: "DISPUTED"), disputed_at:)
        end

        def past(now) = disputed_at && disputed_at <= now ? since : before
        def happened? = !before.stopped?
      end

      attr_reader :buyers, :shops

      # buyers, shops: { id => when it joined }.
      # watcher: looks across the checks too, as Flink does.
      def initialize(buyers:, shops:, watcher: nil)
        @watcher = watcher
        @buyers = buyers.dup
        @shops = shops.dup
        @kept = Hash.new { |all, column| all[column] = Hash.new { |keys, key| keys[key] = [] } }
        @devices = Hash.new { |all, buyer_id| all[buyer_id] = {} }
        @pairs = {}
      end

      # Scores one thing somebody does. outcome: what the bank says if it gets that far.
      def check(attempt, enforced: false, outcome: nil, disputed_at: nil)
        seen = picture(attempt)
        signals = Signals.from(attempt, seen)
        verdict = Judge.call(attempt, seen, signals)
        outcome = nil if enforced && verdict.action == "BLOCK" # the bank was never asked
        @watcher&.saw(attempt, verdict, signals, enforced:, outcome:)
        keep(Kept.of(attempt, verdict, enforced:, outcome:, disputed_at:))
        [verdict, signals]
      end

      private

      def picture(attempt)
        browsers = @devices[attempt.buyer_id]
        Picture.empty.with(rows: rows(attempt), account_opened_at: @buyers[attempt.buyer_id],
                           recipient_opened_at: @buyers[attempt.counterparty_id], shop_opened_at: @shops[attempt.merchant_id],
                           device_seen_at: browsers[attempt.device_key], first_device_at: browsers.values.min,
                           sent_before: @pairs.key?([attempt.buyer_id, attempt.counterparty_id]),
                           live: @watcher&.about(attempt) || {})
      end

      def rows(attempt)
        Windows.for(attempt).to_h { |window, key| [window.part, latest(window, key, attempt.at)] }
      end

      def latest(window, key, now)
        found = []
        @kept[window.column][key].reverse_each do |kept|
          break if found.size == window.limit || now - kept.attempt.at >= window.seconds

          found << kept.past(now) if window.only.nil? || window.only == kept.attempt.operation
        end
        found
      end

      def keep(kept)
        attempt = kept.attempt
        Windows::BY_OPERATION.values.flatten.map(&:column).uniq.each do |column|
          key = attempt.public_send(column)
          @kept[column][key] << kept if key
        end
        @devices[attempt.buyer_id][attempt.device_key] ||= attempt.at if attempt.buyer_id && attempt.device_key
        @pairs[[attempt.buyer_id, attempt.counterparty_id]] = true if attempt.counterparty_id && kept.happened?
      end
    end
  end
end
