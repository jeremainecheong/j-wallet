# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for planned payments (packs/schedules).
    class SchedulesService < Jwallet::Core::V1::SchedulesService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_schedules(request, _call)
        schedule_errors do
          all = Schedules.list(@db, wallet_id: request.wallet_id)
          V1::ListSchedulesResponse.new(schedules: all.map { |schedule| schedule_proto(schedule) })
        end
      end

      def create_schedule(request, _call)
        schedule_errors do
          terms = { note: request.note, every: name(request.every, "SCHEDULE_EVERY_"), first_on: request.first_on,
                    until_on: request.until_on, time_zone: request.time_zone }
          to = { to_wallet_id: presence(request.to_wallet_id), pot_id: presence(request.pot_id) }
          id = Schedules.create(@db, **idempotency(request), wallet_id: request.wallet_id, amount: money(request.amount),
                                                             **to, **terms)
          answer_with(request.wallet_id, id)
        end
      end

      def update_schedule(request, _call)
        schedule_errors do
          Schedules.update(@db, wallet_id: request.wallet_id, schedule_id: request.schedule_id,
                                amount_minor: request.amount_minor, note: request.note)
          answer_with(request.wallet_id, request.schedule_id)
        end
      end

      def change_schedule(request, _call)
        schedule_errors do
          Schedules.change(@db, wallet_id: request.wallet_id, schedule_id: request.schedule_id,
                                change: name(request.change, "SCHEDULE_CHANGE_"), skip_on: request.skip_on)
          answer_with(request.wallet_id, request.schedule_id)
        end
      end

      def run_schedules(request, _call)
        schedule_errors do
          looked_at, moved = Schedules.run_due(@db, limit: limit(request))
          V1::RunSchedulesResponse.new(looked_at:, moved:)
        end
      end

      def warn_schedules(request, _call)
        schedule_errors do
          looked_at, warned = Schedules.warn_short(@db, limit: limit(request))
          V1::WarnSchedulesResponse.new(looked_at:, warned:)
        end
      end

      private

      def schedule_errors(&)
        handle(&)
      rescue Schedules::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Schedules::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Schedules::TooMany => e
        fail_with GRPC::FailedPrecondition, e.message, "too_many_schedules"
      end

      def limit(request) = request.limit.zero? ? 200 : request.limit
      def presence(text) = text.empty? ? nil : text
      def name(value, prefix) = value.to_s.delete_prefix(prefix)

      def answer_with(wallet_id, schedule_id)
        V1::ScheduleResponse.new(schedule: schedule_proto(Schedules.find!(@db, wallet_id:, schedule_id:)))
      end

      def schedule_proto(row)
        V1::Schedule.new(id: row[:id], amount: V1::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                         note: row[:note], every: :"SCHEDULE_EVERY_#{row[:every]}", first_on: row[:first_on].to_s,
                         next_on: row[:next_on].to_s, until_on: row[:until_on].to_s, paused: row[:status] == "PAUSED",
                         ended: row[:status] == "ENDED", misses: row[:misses], missed_why: row[:missed_why].to_s,
                         to_email: row[:to_email].to_s, to_owner_id: row[:to_owner_id].to_s, pot_id: row[:pot_id].to_s,
                         pot_name: row[:pot_name].to_s)
      end
    end
  end
end
