# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for questions from the help centre (packs/help_desk).
    class HelpDeskService < Jwallet::Core::V1::HelpDeskService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def ask_for_help(request, _call)
        handle do
          V1::AskForHelpResponse.new(reference: HelpDesk.ask(@db, **request.to_h.slice(:id, :email, :name, :topic, :body)))
        end
      end

      def open_help_link(request, _call) = handle { conversation(HelpDesk.open_link(@db, secret: request.secret)) }

      def reply_by_link(request, _call)
        handle { conversation(HelpDesk.reply(@db, secret: request.secret, id: request.id, body: request.body)) }
      end

      def list_help_requests(request, _call)
        handle do
          found, cursor, open_count = HelpDesk.list(@db, token: staff(request)[:token], state: request.state,
                                                         cursor: request.cursor)
          V1::ListHelpRequestsResponse.new(requests: found.map { conversation(it) }, next_cursor: cursor.to_s, open_count:)
        end
      end

      def get_help_request(request, _call)
        handle { conversation(HelpDesk.find(@db, **staff(request), id: request.request_id)) }
      end

      def answer_help_request(request, _call)
        handle do
          conversation(HelpDesk.answer(@db, **staff(request), request_id: request.request_id, id: request.id, body: request.body,
                                                              internal: request.internal))
        end
      end

      def close_help_request(request, _call)
        handle { conversation(HelpDesk.close(@db, **staff(request), id: request.request_id)) }
      end

      private

      def handle(&)
        super
      rescue Operators::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "session_ended"
      rescue HelpDesk::NotAllowed => e
        fail_with GRPC::PermissionDenied, e.message, "role_not_allowed"
      rescue HelpDesk::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue HelpDesk::TooMany => e
        fail_with GRPC::ResourceExhausted, e.message, "too_many_requests"
      rescue HelpDesk::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      end

      def staff(request) = { token: request.staff&.session_token.to_s, ip: request.staff&.ip }

      def conversation(found)
        customers = found.customers.map do |owner|
          V1::HelpCustomer.new(customer: V1::CustomerRef.new(kind: owner.ref.kind, id: owner.ref.id), name: owner.name)
        end
        V1::HelpRequest.new(**found.to_h.slice(:id, :reference, :topic, :state, :email, :name),
                            created_at_unix: found.created_at.to_i, state_since_unix: found.state_since.to_i,
                            address_confirmed: found.confirmed, customers:, messages: found.messages.map { message(it) })
      end

      def message(said)
        V1::HelpMessage.new(**said.to_h.slice(:id, :author, :body, :internal, :staff_name), created_at_unix: said.created_at.to_i)
      end
    end
  end
end
