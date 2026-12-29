# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Core
    # bin/restrict: how staff stop one product for one buyer or shop, and let
    # it go again. The ops console only reads, so this is the way to do it.
    class RestrictCommand
      USAGE = <<~TEXT
        bin/restrict stop buyer BUYER_ID top_up|send_money REASON BY_EMAIL
        bin/restrict stop merchant MERCHANT_ID accept_payments|receive_payouts REASON BY_EMAIL
        bin/restrict lift buyer|merchant RESTRICTION_ID BY_EMAIL
        bin/restrict list buyer|merchant ID
        BY_EMAIL is the operator doing it; see bin/operator list.
      TEXT
      PACKS = { "buyer" => Identity, "merchant" => Onboarding }.freeze
      REFUSALS = [Identity::InvalidRequest, Identity::NotFound, Onboarding::InvalidRequest, Merchants::NotFound,
                  Operators::NotFound].freeze

      class Refused < StandardError; end

      def initialize(db)
        @db = db
      end

      # Returns the lines to print. Raises Refused with what to correct.
      def call(command = nil, kind = nil, *args)
        pack = PACKS[kind]
        case [command, args.length]
        in ["stop", 4] if pack then [stop(pack, "#{kind}_id": args[0], product: args[1], reason: args[2], email: args[3])]
        in ["lift", 2] if pack then [lift(pack, *args)]
        in ["list", 1] if pack then list(pack, *args)
        else raise Refused, USAGE
        end
      rescue *REFUSALS => e
        raise Refused, e.message
      end

      private

      def stop(pack, email:, **what)
        line(pack.restrict(@db, actor: operator_id(email), key: SecureRandom.uuid, **what))
      end

      def lift(pack, restriction_id, email)
        line(pack.lift_restriction(@db, actor: operator_id(email), restriction_id:))
      end

      def list(pack, id)
        raise Refused, "#{id} is not a UUID" unless Jwallet::Shared::Ids.uuid?(id)

        rows = pack.active_restrictions(@db, id)
        return ["nothing is stopped"] if rows.empty?

        rows.map { |r| [r[:id], r[:product], r[:reason], r[:created_by], r[:created_at]].join("\t") }
      end

      def line(restriction)
        state = restriction["lifted"] ? "allowed again" : "stopped"
        "#{restriction['product']} #{state} (restriction #{restriction['restriction_id']})"
      end

      # A name in the audit log has to be a real one.
      def operator_id(email)
        row = Operators.list(@db).find { |o| o[:email] == email.to_s.strip.downcase && o[:status] == "ACTIVE" }
        row ? row[:id] : raise(Refused, "#{email} is not an active operator; see bin/operator list")
      end
    end
  end
end
