# frozen_string_literal: true

module Jwallet
  module Core
    # bin/feature: the switches without the ops console, for when that is what
    # is broken. Every running core follows within half a second.
    class FeatureCommand
      USAGE = <<~TEXT
        bin/feature list
        bin/feature show FEATURE
        bin/feature stop FEATURE BY_EMAIL [NOTE]
        bin/feature start FEATURE BY_EMAIL [NOTE]
        bin/feature percentage FEATURE 0-100 BY_EMAIL [NOTE]
        bin/feature shop FEATURE MERCHANT_ID on|off|clear BY_EMAIL [NOTE]
        BY_EMAIL is the operator doing it; see bin/operator list.
      TEXT
      REFUSALS = [::Features::InvalidRequest, ::Features::NotFound, ::Features::NotAllowed, Merchants::NotFound].freeze
      DECISIONS = { "on" => "SHOP_ON", "off" => "SHOP_OFF", "clear" => "SHOP_CLEAR" }.freeze

      class Refused < StandardError; end

      def initialize(db)
        @db = db
      end

      # Returns the lines to print. Raises Refused with what to correct.
      def call(*args)
        case args
        in ["list"] then ::Features.desk(@db).list(nil).map { line(it) }
        in ["show", key] then show(::Features.desk(@db).page(key))
        in ["stop" | "start" => action, key, email, *note] then change(key, action.upcase, email, note)
        in ["percentage", key, /\A\d{1,3}\z/ => number, email, *note]
          change(key, "PERCENTAGE", email, note, percentage: Integer(number, 10))
        in ["shop", key, merchant_id, "on" | "off" | "clear" => decision, email, *note]
          change(key, DECISIONS.fetch(decision), email, note, merchant_id:)
        else raise Refused, USAGE
        end
      rescue *REFUSALS => e
        raise Refused, e.message
      end

      private

      def change(key, action, email, note, merchant_id: nil, percentage: nil)
        desk = ::Features.desk(@db, operator(email))
        [line(desk.change(key, action, version: nil, merchant_id:, percentage:, note: note.join(" ")).entry)]
      end

      def show(page)
        [line(page.entry), page.entry.feature.off,
         *page.shops.map { "  #{it.enabled ? 'on ' : 'off'}  #{it.merchant_id}  #{it.name}" },
         *page.changes.map { "  #{it.created_at.utc.iso8601}  #{it.action}  #{it.by || 'by itself'}  #{it.note}".rstrip }]
      end

      def line(entry)
        state = entry.switch.stopped ? "STOPPED" : "#{entry.switch.percentage}%"
        format("%-18<key>s %-8<state>s %<on>d shops on, %<off>d off", key: entry.feature.key, state:, on: entry.shops_on,
                                                                      off: entry.shops_off)
      end

      # A name in the audit log has to be a real one.
      def operator(email)
        Operators.list(@db).find { |o| o[:email] == email.to_s.strip.downcase && o[:status] == "ACTIVE" } or
          raise(Refused, "#{email} is not an active operator; see bin/operator list")
      end
    end
  end
end
