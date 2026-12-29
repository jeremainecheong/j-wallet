# frozen_string_literal: true

require "jwallet/mailer"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for email preferences and the demo inbox. The rules live
    # in the mailer library (ruby/mailer), which also sends the emails.
    class EmailsService < Jwallet::Core::V1::EmailsService::Service
      include GrpcSupport

      def initialize(db: Core.db, demo_inbox: ENV["JWALLET_DEMO_INBOX"] == "1")
        super()
        @db = db
        @demo_inbox = demo_inbox
      end

      def list_email_preferences(request, _call)
        preference_errors do
          V1::ListEmailPreferencesResponse.new(preferences: protos(Mailer::Preferences.list(@db, request.owner)))
        end
      end

      def set_email_preference(request, _call)
        preference_errors do
          changed = Mailer::Preferences.set(@db, request.owner, request.category, request.enabled)
          V1::SetEmailPreferenceResponse.new(preferences: protos(changed))
        end
      end

      def list_demo_inbox(request, _call)
        demo_only!
        emails = Mailer::DemoInbox.list(@db, recipient: request.recipient)
        V1::ListDemoInboxResponse.new(emails: emails.map { demo_email(it) })
      end

      def get_demo_email(request, _call)
        demo_only!
        row = Mailer::DemoInbox.find(@db, request.id) or fail_with GRPC::NotFound, "email not found", "resource_missing"
        V1::GetDemoEmailResponse.new(email: demo_email(row))
      end

      private

      def demo_only!
        fail_with GRPC::FailedPrecondition, "the demo inbox is off", "demo_inbox_off" unless @demo_inbox
      end

      def preference_errors(&)
        handle(&)
      rescue Mailer::Preferences::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      end

      def protos(preferences) = preferences.map { V1::EmailPreference.new(**it) }

      def demo_email(row)
        V1::DemoEmail.new(id: row[:id], recipient: row[:recipient], sender: row[:sender], subject: row[:subject],
                          preview: row[:preview], sent_at_unix: row[:sent_at].to_i, html: row[:html].to_s, text: row[:text].to_s)
      end
    end
  end
end
