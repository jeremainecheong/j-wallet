# frozen_string_literal: true

module Mutations
  # Finds the buyer who is to get money, by email or buyer id.
  module Recipients
    # Wrong addresses a buyer may try in a day. Past it, sending by email
    # stops until the next day (sending by buyer id still works).
    EMAIL_MISSES_PER_DAY = 10

    # A refusal with its own user error code, so the app can say what to do.
    class Refused < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    private

    # The recipient's buyer id.
    def find_recipient(to_email:, to_buyer_id:)
      to_email.present? ? recipient_by_email!(to_email, to_buyer_id) : recipient!(to_buyer_id)
    end

    def recipient!(to_buyer_id)
      id = to_buyer_id.to_s.strip.downcase
      raise Wallets::Invalid, "Enter the recipient's email or buyer id" if id.empty?
      raise Wallets::Invalid, "Enter the recipient's buyer id (a UUID)" unless Wallets::UUID.match?(id)
      raise Wallets::Invalid, "You cannot send money to yourself" if id == buyer_id!.downcase

      id
    end

    # Only buyers who have signed up can receive: money is never parked for an
    # address nobody controls yet. Saying "nobody has that email" lets a sender
    # learn who has an account, so only buyers who may send can ask, and only
    # a few wrong addresses a day.
    def recipient_by_email!(email, to_buyer_id)
      raise Wallets::Invalid, "Give the recipient's email or buyer id, not both" if to_buyer_id.present?

      may_look_up_emails!
      account = core.buyers.find_buyer_by_email(Jwallet::Core::V1::FindBuyerByEmailRequest.new(email:),
                                                deadline: core_deadline).account
      recipient!(account.buyer_id)
    rescue GRPC::NotFound
      Rails.cache.increment(misses_key, 1, expires_in: 1.day)
      raise Refused.new(:NOT_FOUND, "Nobody has a jwallet account with that email yet")
    rescue GRPC::InvalidArgument
      raise Wallets::Invalid, "Enter a valid email address"
    end

    def may_look_up_emails!
      if Kyc.find(core, buyer_id: buyer_id!, deadline: core_deadline).tier == "UNVERIFIED"
        raise Refused.new(:VERIFICATION_REQUIRED, "Add your name and country before sending money")
      end
      return if Rails.cache.read(misses_key, raw: true).to_i < EMAIL_MISSES_PER_DAY

      raise Refused.new(:RATE_LIMITED, "Too many tries to find people by email today. " \
                                       "Send by buyer id, or try again tomorrow.")
    end

    # Visitors to the shared demo are all one buyer, so there it counts by address.
    def misses_key
      who = SharedDemo.on? ? CallerAddress.group(context[:address].to_s) : buyer_id!
      "send-money:email-misses:#{who}:#{Time.now.utc.to_date}"
    end
  end
end
