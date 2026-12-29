# frozen_string_literal: true

module Jwallet
  module Demo
    # The demo wipes and rewrites a whole database and lets anyone in without
    # a password, so it runs only where that is certainly fine: switched on by
    # name, with test keys, against the offline Stripe fake, on a database
    # that is empty or already the demo's own.
    module Guard
      class Refused < StandardError; end

      module_function

      def check_settings!(env = ENV)
        raise Refused, "set JWALLET_DEMO=1 to run the demo world" unless env["JWALLET_DEMO"] == "1"
        raise Refused, "live payments are on; the demo never runs beside them" if env["JWALLET_LIVE_MODE"] == "1"

        live = env.select { |_, value| value.to_s.match?(/\A(sk|rk|pk)_live_/) }.keys
        raise Refused, "#{live.join(', ')} holds a live Stripe key; the demo only runs with test keys" if live.any?
      end

      def check_stripe!(stripe)
        stripe.control("state").key?("seed") or raise Refused, "STRIPE_API_BASE is not the Stripe fake"
      rescue FakeStripe::Error => e
        raise Refused, "STRIPE_API_BASE is not the Stripe fake (#{e.message})"
      end

      # A database with merchants but no demo marker belongs to someone else.
      def check_database!(admin)
        return if World.load(admin)

        others = admin[Sequel[:onboarding][:merchants]].count + admin[Sequel[:identity][:buyer_accounts]].count
        return if others.zero?

        raise Refused, "this database already holds #{others} merchants and buyers the demo did not make; " \
                       "point the demo at an empty one (make reset)"
      end
    end
  end
end
