# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the wallet pack: converts messages, calls the use
    # case, and maps domain errors to gRPC status codes.
    class WalletService < Jwallet::Core::V1::WalletService::Service
      include GrpcSupport

      def initialize(db: Core.db, allow_test_funding: ENV["JWALLET_ALLOW_TEST_FUNDING"] == "1")
        super()
        @db = db
        @allow_test_funding = allow_test_funding
      end

      def open_wallet(request, _call)
        handle { V1::OpenWalletResponse.new(wallet_id: Wallet.open(@db, owner_id: request.owner_id, currency: request.currency)) }
      end

      def get_balance(request, _call)
        handle do
          available = Wallet.balance(@db, request.wallet_id)
          V1::GetBalanceResponse.new(available: to_proto(available),
                                     reserved: V1::Money.new(amount_minor: 0,
                                                             currency: available.currency))
        end
      end

      def transfer(request, _call)
        handle do
          result = Wallet.transfer(@db, **idempotency(request), from_wallet_id: request.from_wallet_id,
                                                                to_wallet_id: request.to_wallet_id, amount: money(request.amount))
          V1::TransferResponse.new(transfer_id: result.fetch("transfer_id"), journal_id: result.fetch("journal_id"))
        end
      end

      def fund_for_test(request, _call)
        raise GRPC::PermissionDenied, "test funding is disabled on this server" unless @allow_test_funding

        handle do
          result = Wallet.fund_for_test(@db, **idempotency(request), wallet_id: request.wallet_id, amount: money(request.amount))
          V1::FundForTestResponse.new(journal_id: result.fetch("journal_id"))
        end
      end
    end
  end
end
