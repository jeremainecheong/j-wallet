# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for asking people for money (packs/requests).
    class MoneyRequestsService < Jwallet::Core::V1::MoneyRequestsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_ask(request, _call)
        request_errors do
          shares = request.shares.map { |share| { email: share.email, amount_minor: share.amount_minor } }
          id = MoneyRequests.create(@db, **idempotency(request), requester_id: request.requester_id, total: money(request.total),
                                                                 own_share: request.own_share_minor, shares:,
                                                                 note: request.note, order_id: request.order_id)
          answer_with(id)
        end
      end

      def list_asks(request, _call)
        request_errors do
          asks, next_cursor = MoneyRequests.asks(@db, requester_id: request.requester_id, limit: request.limit,
                                                      cursor: request.cursor)
          V1::ListAsksResponse.new(asks: asks.map { |ask| ask_proto(ask) }, next_cursor: next_cursor.to_s)
        end
      end

      def list_incoming(request, _call)
        request_errors do
          requests = MoneyRequests.incoming(@db, buyer_id: request.buyer_id)
          V1::ListIncomingResponse.new(requests: requests.map { |row| request_proto(row) })
        end
      end

      def get_money_request(request, _call)
        request_errors do
          row = MoneyRequests.find!(@db, request.id, viewer_id: request.viewer_id)
          V1::MoneyRequestResponse.new(request: request_proto(row))
        end
      end

      def pay_money_request(request, _call)
        request_errors do
          result = MoneyRequests.pay(@db, **idempotency(request), request_id: request.id, buyer_id: request.buyer_id)
          V1::PayMoneyRequestResponse.new(transfer_id: result.fetch("transfer_id"))
        end
      end

      def decline_money_request(request, _call)
        request_errors do
          MoneyRequests.decline(@db, request_id: request.id, block: request.block)
          V1::MoneyRequestResponse.new(request: request_proto(MoneyRequests.find!(@db, request.id)))
        end
      end

      def remind_money_request(request, _call)
        request_errors { answer_with(MoneyRequests.remind(@db, request_id: request.id, requester_id: request.requester_id)) }
      end

      def close_money_requests(request, _call)
        request_errors do
          request_id = request.request_id.empty? ? nil : request.request_id
          answer_with(MoneyRequests.close(@db, requester_id: request.requester_id, ask_id: request.ask_id, request_id:,
                                               settled: request.settled))
        end
      end

      def list_blocked_requesters(request, _call)
        request_errors { blocked(request.buyer_id) }
      end

      def unblock_requester(request, _call)
        request_errors do
          MoneyRequests.unblock(@db, buyer_id: request.buyer_id, requester_id: request.requester_id)
          blocked(request.buyer_id)
        end
      end

      private

      def request_errors(&)
        handle(&)
      rescue MoneyRequests::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue BuyerAccounts::NotFound
        fail_with GRPC::FailedPrecondition, "Sign in with your email to ask for money or pay a request", "account_required"
      rescue MoneyRequests::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue MoneyRequests::Closed => e
        fail_with GRPC::FailedPrecondition, e.message, "request_closed"
      rescue MoneyRequests::ReminderTooSoon => e
        fail_with GRPC::FailedPrecondition, e.message, "reminder_too_soon"
      rescue MoneyRequests::TooMany => e
        fail_with GRPC::ResourceExhausted, e.message, "too_many_requests"
      end

      def answer_with(ask_id) = V1::AskResponse.new(ask: ask_proto(MoneyRequests.ask!(@db, ask_id)))

      def blocked(buyer_id)
        rows = MoneyRequests.blocked(@db, buyer_id:)
        V1::ListBlockedRequestersResponse.new(blocked: rows.map { |row| V1::BlockedRequester.new(**row) })
      end

      def ask_proto(ask)
        V1::Ask.new(id: ask[:id], total: minor(ask, :total), own_share: minor(ask, :own_share), note: ask[:note],
                    merchant_name: ask[:merchant_name].to_s, order_id: ask[:order_id].to_s, created_at: time(ask[:created_at]),
                    shares: ask[:shares].map { |share| share_proto(share) })
      end

      def share_proto(share)
        V1::AskShare.new(id: share[:id], email: share[:payer_email], amount: minor(share, :amount), status: status(share),
                         reminders: share[:reminders], remind_from: time(share[:remind_from]),
                         expires_at: time(share[:expires_at]), resolved_at: time(share[:resolved_at]))
      end

      def request_proto(row)
        V1::MoneyRequest.new(id: row[:id], amount: minor(row, :amount), total: minor(row, :total), status: status(row),
                             merchant_name: row[:merchant_name].to_s, created_at: time(row[:created_at]),
                             expires_at: time(row[:expires_at]),
                             **row.slice(:note, :requester_id, :requester_email, :payer_hint, :for_viewer, :known))
      end

      def status(row) = :"MONEY_REQUEST_STATUS_#{row[:status]}"
      def minor(row, column) = V1::Money.new(amount_minor: row[column], currency: row[:currency])
      def time(at) = at && Google::Protobuf::Timestamp.new(seconds: at.to_i, nanos: at.nsec)
    end
  end
end
