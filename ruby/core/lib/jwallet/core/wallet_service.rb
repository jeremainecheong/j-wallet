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
        handle do
          wallet = Wallet.open_with_balance(@db, owner_id: request.owner_id, currency: request.currency)
          V1::OpenWalletResponse.new(wallet_id: wallet.fetch(:id), available: to_proto(wallet.fetch(:available)))
        end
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

      def list_activity(request, _call)
        handle do
          page = Wallet.activity(@db, wallet_id: request.wallet_id, limit: request.limit, cursor: request.cursor)
          V1::ListActivityResponse.new(entries: page.entries.map { |entry| activity_proto(entry) },
                                       next_cursor: page.next_cursor.to_s)
        end
      end

      def fund_for_test(request, _call)
        raise GRPC::PermissionDenied, "test funding is disabled on this server" unless @allow_test_funding

        handle do
          result = Wallet.fund_for_test(@db, **idempotency(request), wallet_id: request.wallet_id, amount: money(request.amount))
          V1::FundForTestResponse.new(journal_id: result.fetch("journal_id"))
        end
      end

      private

      def activity_proto(entry)
        V1::ActivityEntry.new(
          id: entry.id, kind: :"ACTIVITY_KIND_#{entry.kind.upcase}", amount: to_proto(entry.amount),
          created_at: Google::Protobuf::Timestamp.new(seconds: entry.created_at.to_i, nanos: entry.created_at.nsec),
          order_id: entry.order_id.to_s, order_reference: entry.order_reference.to_s,
          merchant_name: entry.merchant_name.to_s, counterparty_owner_id: entry.counterparty_owner_id.to_s,
          journal_id: entry.journal_id.to_s, counterparty_email: entry.counterparty_email.to_s,
          pending: entry.pending, money_request_id: entry.money_request_id.to_s, note: entry.note.to_s,
          reward_minor: entry.reward_minor, pot_name: entry.pot_name.to_s, planned: entry.planned, **source_proto(entry)
        )
      end

      # The card or bank account an entry's money came from.
      def source_proto(entry)
        { card_brand: entry.card_brand.to_s, card_last4: entry.card_last4.to_s,
          bank_name: entry.bank_name.to_s, bank_last4: entry.bank_last4.to_s }
      end
    end
  end
end
