# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for buyer accounts and saved cards (packs/identity).
    class BuyersService < Jwallet::Core::V1::BuyersService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def start_sign_in(request, _call)
        sign_in_errors do
          result = BuyerAccounts.start_sign_in(@db, email: request.email)
          code = ENV["JWALLET_SHOW_SIGN_IN_CODES"] == "1" ? result.fetch("code") : ""
          V1::StartSignInResponse.new(sign_in_id: result.fetch("sign_in_id"), code:,
                                      expires_at_unix: result.fetch("expires_at").to_i)
        end
      end

      def verify_sign_in(request, _call)
        sign_in_errors do
          result = BuyerAccounts.verify_sign_in(@db, sign_in_id: request.sign_in_id, code: request.code)
          buyer = result.fetch("account")
          claim_kept_rewards(buyer)
          V1::VerifySignInResponse.new(account: account(buyer), created: result.fetch("created"))
        end
      end

      def get_buyer_account(request, _call)
        sign_in_errors { V1::GetBuyerAccountResponse.new(account: account(BuyerAccounts.find!(@db, request.buyer_id))) }
      end

      def sign_out_everywhere(request, _call)
        sign_in_errors do
          V1::GetBuyerAccountResponse.new(account: account(BuyerAccounts.sign_out_everywhere!(@db, request.buyer_id)))
        end
      end

      def find_buyer_by_email(request, _call)
        sign_in_errors do
          V1::GetBuyerAccountResponse.new(account: account(BuyerAccounts.find_by_email!(@db, request.email)))
        end
      end

      def get_card_setup(request, _call)
        sign_in_errors do
          setup = SavedPaymentMethods.setup(@db, buyer_id: request.buyer_id)
          V1::GetCardSetupResponse.new(**setup.transform_keys(&:to_sym))
        end
      end

      def record_stripe_customer(request, _call)
        sign_in_errors do
          id = SavedPaymentMethods.record_customer(@db, buyer_id: request.buyer_id,
                                                        stripe_customer_id: request.stripe_customer_id)
          V1::RecordStripeCustomerResponse.new(stripe_customer_id: id)
        end
      end

      def record_saved_payment_method(request, _call)
        sign_in_errors do
          card = SavedPaymentMethods.record(@db, buyer_id: request.buyer_id,
                                                 stripe_payment_method_id: request.stripe_payment_method_id,
                                                 brand: request.brand, last4: request.last4,
                                                 exp_month: request.exp_month, exp_year: request.exp_year)
          V1::SavedPaymentMethodResponse.new(payment_method: card_proto(card))
        end
      end

      def list_saved_payment_methods(request, _call)
        sign_in_errors do
          cards = SavedPaymentMethods.list(@db, buyer_id: request.buyer_id)
          V1::ListSavedPaymentMethodsResponse.new(payment_methods: cards.map { |card| card_proto(card) })
        end
      end

      def get_saved_payment_method(request, _call)
        sign_in_errors do
          card = SavedPaymentMethods.find!(@db, buyer_id: request.buyer_id, id: request.saved_payment_method_id)
          V1::SavedPaymentMethodResponse.new(payment_method: card_proto(card),
                                             stripe_customer_id: card["stripe_customer_id"].to_s)
        end
      end

      def set_default_payment_method(request, _call)
        sign_in_errors do
          card = SavedPaymentMethods.set_default(@db, buyer_id: request.buyer_id, id: request.saved_payment_method_id)
          V1::SavedPaymentMethodResponse.new(payment_method: card_proto(card))
        end
      end

      def remove_saved_payment_method(request, _call)
        sign_in_errors do
          card = SavedPaymentMethods.remove(@db, buyer_id: request.buyer_id, id: request.saved_payment_method_id)
          V1::SavedPaymentMethodResponse.new(payment_method: card_proto(card))
        end
      end

      private

      # What this address earned by paying without an account. The sign-in has
      # worked by now: if this does not, the next one tries again.
      def claim_kept_rewards(account)
        ::Rewards.claim_kept(@db, buyer_id: account.fetch("buyer_id"), email: account.fetch("email"))
      rescue Sequel::Error, Jwallet::Shared::Db::RetriesExhausted => e
        warn "rewards kept for a buyer were not claimed: #{e.class}"
      end

      def card_proto(card)
        V1::SavedPaymentMethod.new(id: card["id"], stripe_payment_method_id: card["stripe_payment_method_id"],
                                   brand: card["brand"], last4: card["last4"], exp_month: card["exp_month"],
                                   exp_year: card["exp_year"], is_default: card["is_default"],
                                   created_at_unix: card["created_at"].to_i)
      end

      # Buyer account errors, then the shared mapping.
      def sign_in_errors(&)
        handle(&)
      rescue BuyerAccounts::CodeInvalid => e
        fail_with GRPC::Unauthenticated, e.message, "code_invalid"
      rescue BuyerAccounts::CodeExpired => e
        fail_with GRPC::Unauthenticated, e.message, "code_expired"
      rescue BuyerAccounts::NotFound, SavedPaymentMethods::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue BuyerAccounts::InvalidRequest, SavedPaymentMethods::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue BuyerAccounts::TooManyCodes => e
        fail_with GRPC::ResourceExhausted, e.message, "too_many_codes"
      end

      def account(hash)
        valid_after = hash["sessions_valid_after"]
        V1::BuyerAccount.new(buyer_id: hash.fetch("buyer_id"), email: hash.fetch("email"),
                             created_at_unix: hash.fetch("created_at").to_i,
                             sessions_valid_after_unix_ms: valid_after ? (valid_after.to_r * 1000).ceil : 0)
      end
    end
  end
end
