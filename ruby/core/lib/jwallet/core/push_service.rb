# frozen_string_literal: true

require "jwallet/mailer"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for notifications on phones and computers. The rules live
    # in the mailer library (Mailer::Push), which also sends them.
    class PushService < Jwallet::Core::V1::PushService::Service
      include GrpcSupport

      Push = Jwallet::Mailer::Push

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_push_settings(request, _call)
        push_errors { settings(request, session_id: presence(request.session_id)) }
      end

      # The first time, the device gets a notification that says it worked.
      def save_push_device(request, _call)
        push_errors do
          Jwallet::Shared::Db.transaction(@db) do
            id = Push::Devices.save(@db, session_id: presence(request.session_id),
                                         **request.to_h.slice(:owner, :endpoint, :p256dh, :auth, :show_details))
            Push::Queue.greet(@db, id)
          end
          settings(request)
        end
      end

      def remove_push_device(request, _call)
        push_errors do
          Push::Devices.remove(@db, audience: request.audience, endpoint: request.endpoint)
          V1::RemovePushDeviceResponse.new
        end
      end

      def set_push_preference(request, _call)
        push_errors do
          Push::Choices.set(@db, request.owner, request.category, request.enabled)
          settings(request)
        end
      end

      private

      def settings(request, **)
        device = Push::Devices.seen(@db, owner: request.owner, endpoint: request.endpoint, **)
        V1::PushSettings.new(public_key: Push::Key.public_key, on: !device.nil?,
                             show_details: device.to_h.fetch(:show_details, false),
                             preferences: Push::Choices.list(@db, request.owner).map { V1::PushPreference.new(**it) })
      end

      def presence(text) = text.empty? ? nil : text

      def push_errors(&)
        handle(&)
      rescue Push::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      end
    end
  end
end
