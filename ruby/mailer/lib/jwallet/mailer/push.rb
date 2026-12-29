# frozen_string_literal: true

require "digest"
require "json"
require "openssl"
require "uri"

require_relative "push/key"
require_relative "push/devices"
require_relative "push/choices"
require_relative "push/queue"

module Jwallet
  module Mailer
    # Notifications on a phone or computer, through the browser's own push
    # service (web push). They sit beside the emails: the same events, their
    # own choices, a queue of their own.
    #
    # A lock screen is read by whoever holds the phone. So a notification says
    # what happened, and only a device whose owner asked for it gets amounts
    # and names. Content is encrypted for the one browser it is for; the push
    # service in between cannot read it.
    module Push
      class InvalidRequest < StandardError; end

      # What each kind of owner can be told about, in display order.
      Category = Data.define(:name, :audience, :title, :description)
      CATEGORIES = [
        ["transfers", "buyer", "Wallet money", "When someone sends you money, or a planned payment needs you"],
        ["requests", "buyer", "Requests", "When someone asks you for money, or answers you"],
        ["refunds", "buyer", "Refunds", "When a shop sends money back"],
        ["pickups", "buyer", "Orders to pick up", "When something you ordered ahead is ready"],
        ["shops", "buyer", "Messages from shops", "When a shop you agreed to hear from writes to you"],
        ["orders", "user", "Online orders", "When a customer orders ahead"],
        ["sales", "user", "Sales", "When a customer pays"],
        ["payouts", "user", "Payouts", "When a payout reaches your bank, or fails"],
        ["disputes", "user", "Disputes", "When a customer disputes a payment, and how it ended"]
      ].map { |name, audience, title, description| Category.new(name:, audience:, title:, description:) }.freeze

      module_function

      def categories(audience) = CATEGORIES.select { it.audience == audience }

      # "buyer" or "user".
      def audience!(owner)
        kind, id = owner.to_s.split(":", 2)
        return kind if %w[buyer user].include?(kind) && Jwallet::Shared::Ids.uuid?(id)

        raise InvalidRequest, "owner must be buyer:<id> or user:<id>"
      end
    end
  end
end
