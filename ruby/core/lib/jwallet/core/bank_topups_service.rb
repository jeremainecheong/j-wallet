# frozen_string_literal: true

require_relative "grpc_support"
require_relative "topup_messages"

module Jwallet
  module Core
    # gRPC transport for linked bank accounts, bank top-ups and automatic
    # top-ups (packs/funding).
    class BankTopupsService < Jwallet::Core::V1::BankTopupsService::Service
      include GrpcSupport
      include TopupMessages

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def record_bank_account(request, _call)
        bank_handle do
          account = BankAccounts.record(@db, **request.to_h)
          V1::BankAccountResponse.new(bank_account: account_proto(account))
        end
      end

      def remove_bank_account(request, _call)
        bank_handle do
          account = BankAccounts.remove(@db, buyer_id: request.buyer_id, id: request.bank_account_id)
          V1::BankAccountResponse.new(bank_account: account_proto(account))
        end
      end

      def get_bank_funding(request, _call)
        bank_handle do
          overview = BankTopups.overview(@db, wallet_id: request.wallet_id)
          currency = overview.currency
          V1::GetBankFundingResponse.new(
            accounts: overview.accounts.map { |entry| instant_account_proto(entry, currency) },
            arrives_on: overview.arrives_on.iso8601, incoming: overview.incoming.map { |topup| topup_proto(topup) },
            unpaid: overview.unpaid.map { |topup| topup_proto(topup) }, held: minor(overview.held, currency),
            owed: minor(overview.owed, currency), auto_topup: auto_proto(overview.auto)
          )
        end
      end

      def start_bank_topup(request, _call)
        bank_handle do
          result = BankTopups.start(@db, **idempotency(request), wallet_id: request.wallet_id, amount: money(request.amount),
                                                                 bank_account_id: request.bank_account_id)
          V1::StartTopupResponse.new(topup: topup_proto(result.fetch("topup")),
                                     card_attempt: attempt_proto(result.fetch("payment_attempt")))
        end
      end

      def set_auto_topup(request, _call)
        bank_handle do
          source = { bank_account_id: request.bank_account_id, card_id: request.card_id }.reject { |_, id| id.empty? }
          rule = AutoTopups.set(@db, wallet_id: request.wallet_id, **source,
                                     threshold: request.threshold_minor, amount: request.amount_minor,
                                     monthly_cap: request.monthly_cap_minor)
          V1::AutoTopupResponse.new(auto_topup: auto_proto(rule))
        end
      end

      def turn_off_auto_topup(request, _call)
        bank_handle do
          Wallet.find!(@db, request.wallet_id)
          AutoTopups.turn_off(@db, wallet_id: request.wallet_id)
          V1::AutoTopupResponse.new
        end
      end

      # Collect first: a wallet that owes is not topped up from its bank.
      def run_bank_topup_sweep(_request, _call)
        bank_handle do
          collected = Wallet::Owed.collect_all(@db)
          V1::RunBankTopupSweepResponse.new(collected:, attempts: AutoTopups.run_due(@db).map { |a| attempt_proto(a) })
        end
      end

      private

      def bank_handle(&)
        handle(&)
      rescue BankAccounts::NotFound, BuyerAccounts::NotFound, Topups::NotFound, SavedPaymentMethods::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue BankAccounts::InvalidRequest, Topups::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue BankAccounts::Refused => e
        fail_with GRPC::FailedPrecondition, e.message, "bank_account_refused"
      end

      def account_proto(account, **extra)
        V1::BankAccount.new(id: account["id"], stripe_payment_method_id: account["stripe_payment_method_id"],
                            bank_name: account["bank_name"], last4: account["last4"], account_type: account["account_type"],
                            blocked: account["status"] == "BLOCKED", **extra)
      end

      def instant_account_proto(entry, currency)
        account_proto(entry.account, instant_left: minor(entry.instant_left, currency),
                                     instant_limit: minor(entry.instant_limit, currency))
      end

      def auto_proto(rule)
        return nil unless rule

        amounts = %w[threshold amount monthly_cap].to_h { |name| [name.to_sym, minor(rule[name], rule["currency"])] }
        V1::AutoTopup.new(bank_account_id: rule["bank_account_id"].to_s, card_id: rule["card_id"].to_s,
                          paused: rule["status"] == "PAUSED", paused_reason: rule["paused_reason"].to_s,
                          skipped_reason: rule["skipped_reason"].to_s, **amounts)
      end
    end
  end
end
