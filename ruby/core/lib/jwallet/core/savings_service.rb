# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for savings pots and round-ups (packs/savings).
    class SavingsService < Jwallet::Core::V1::SavingsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_pots(request, _call)
        savings_errors do
          all = Savings.overview(@db, wallet_id: request.wallet_id)
          V1::ListPotsResponse.new(pots: all.pots.map { |pot| pot_proto(pot) }, total: amount(all.total, all.currency),
                                   round_ups: round_ups_proto(all.round_ups, all.currency))
        end
      end

      def get_pot(request, _call)
        savings_errors do
          pot = find(request)
          moves, next_cursor = Savings.moves(@db, pot_id: pot[:id], limit: request.limit, cursor: request.cursor)
          V1::GetPotResponse.new(pot: pot_proto(pot), moves: moves.map { |move| move_proto(move, pot[:currency]) },
                                 next_cursor: next_cursor.to_s)
        end
      end

      def create_pot(request, _call)
        savings_errors do
          first = request.first_minor
          raise Savings::InvalidRequest, "The first amount cannot be negative" if first.negative?

          currency = Wallet.find!(@db, request.wallet_id)[:currency]
          first = first.zero? ? nil : Jwallet::Shared::Money.new(amount_minor: first, currency:)
          pot_id = Savings.create(@db, **idempotency(request), wallet_id: request.wallet_id, first:, **terms(request))
          answer_with(request.wallet_id, pot_id)
        end
      end

      def update_pot(request, _call)
        savings_errors do
          Savings.update(@db, wallet_id: request.wallet_id, pot_id: request.pot_id, **terms(request))
          answer_with(request.wallet_id, request.pot_id)
        end
      end

      def move_pot_money(request, _call)
        savings_errors do
          Savings.move(@db, **idempotency(request), wallet_id: request.wallet_id, pot_id: request.pot_id,
                                                    amount: money(request.amount), out: request.out)
          answer_with(request.wallet_id, request.pot_id)
        end
      end

      def close_pot(request, _call)
        savings_errors do
          Savings.close(@db, **idempotency(request), wallet_id: request.wallet_id, pot_id: request.pot_id)
          Schedules.stop_for_pot(@db, pot_id: request.pot_id)
          answer_with(request.wallet_id, request.pot_id)
        end
      end

      def set_round_ups(request, _call)
        savings_errors do
          Savings::RoundUps.set(@db, wallet_id: request.wallet_id, pot_id: request.pot_id, multiple: request.multiple)
          round_ups(request.wallet_id)
        end
      end

      def turn_off_round_ups(request, _call)
        savings_errors do
          Savings::RoundUps.turn_off(@db, wallet_id: request.wallet_id)
          round_ups(request.wallet_id)
        end
      end

      def move_round_ups(request, _call)
        savings_errors do
          Savings::RoundUps.move_now(@db, **idempotency(request), wallet_id: request.wallet_id)
          round_ups(request.wallet_id)
        end
      end

      def run_round_ups(request, _call)
        savings_errors do
          looked_at, moved = Savings::RoundUps.run_due(@db, limit: request.limit.zero? ? 200 : request.limit)
          V1::RunRoundUpsResponse.new(looked_at:, moved:)
        end
      end

      private

      def savings_errors(&)
        handle(&)
      rescue Savings::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Savings::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Savings::Closed => e
        fail_with GRPC::FailedPrecondition, e.message, "pot_closed"
      rescue Savings::TooMany => e
        fail_with GRPC::FailedPrecondition, e.message, "too_many_pots"
      end

      def terms(request) = { name: request.name, goal: request.goal_minor, target_on: request.target_on }
      def find(request) = Savings.find!(@db, wallet_id: request.wallet_id, pot_id: request.pot_id)

      def answer_with(wallet_id, pot_id) = V1::PotResponse.new(pot: pot_proto(Savings.find!(@db, wallet_id:, pot_id:)))

      def round_ups(wallet_id)
        wallet = Wallet.find!(@db, wallet_id)
        V1::RoundUpsResponse.new(round_ups: round_ups_proto(Savings::RoundUps.find(@db, wallet), wallet[:currency]))
      end

      def pot_proto(pot)
        V1::Pot.new(id: pot[:id], name: pot[:name], balance: amount(pot[:balance], pot[:currency]),
                    goal: pot[:goal] && amount(pot[:goal], pot[:currency]), target_on: pot[:target_on].to_s,
                    goal_reached: !pot[:goal_reached_at].nil?, closed: pot[:status] == "CLOSED",
                    created_at: time(pot[:created_at]))
      end

      def move_proto(move, currency)
        V1::PotMove.new(id: move[:id], amount: amount(move[:amount], currency), kind: :"POT_MOVE_KIND_#{move[:kind]}",
                        purchases: move[:purchases].to_i, created_at: time(move[:created_at]))
      end

      def round_ups_proto(rule, currency)
        rule && V1::RoundUps.new(waiting: amount(rule[:waiting], currency), **rule.slice(:pot_id, :multiple, :purchases))
      end

      def amount(minor, currency) = V1::Money.new(amount_minor: minor, currency:)
      def time(at) = Google::Protobuf::Timestamp.new(seconds: at.to_i, nanos: at.nsec)
    end
  end
end
