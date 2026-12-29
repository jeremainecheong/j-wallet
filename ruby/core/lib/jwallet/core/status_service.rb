# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the public status page (packs/status_page).
    class StatusService < Jwallet::Core::V1::StatusService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_status(request, _call)
        page = StatusPage.read(@db, days: request.days.zero? ? StatusPage::MAX_DAYS : request.days)
        V1::GetStatusResponse.new(components: page[:components].map { component(it) }, open: page[:open].map { incident(it) },
                                  past: page[:past].map { incident(it) }, checked_at_unix: page[:checked_at].to_i)
      end

      def record_status_check(request, _call)
        probes = request.probes.to_h { [it.name, it.ok] }
        alerts = request.alerts.map { { name: it.name, severity: it.severity, service: it.service } }
        V1::RecordStatusCheckResponse.new(troubled: StatusPage.check(@db, probes:, alerts:))
      end

      def open_incident(request, _call)
        handle do
          fields = { kind: request.kind, title: request.title, level: request.level, body: request.body,
                     components: request.components.to_a }
          times = { starts_at: time(request.starts_at_unix), ends_at: time(request.ends_at_unix) }
          id = StatusPage.open(@db, **staff(request), id: request.id, **fields, **times)
          incident(StatusPage.find!(@db, id))
        end
      end

      def update_incident(request, _call)
        handle do
          id = StatusPage.update(@db, **staff(request), id: request.id, incident_id: request.incident_id,
                                                        stage: request.stage, body: request.body)
          incident(StatusPage.find!(@db, id))
        end
      end

      private

      def handle(&)
        super
      rescue Operators::Unauthenticated => e
        fail_with GRPC::Unauthenticated, e.message, "session_ended"
      rescue StatusPage::NotAllowed => e
        fail_with GRPC::PermissionDenied, e.message, "role_not_allowed"
      rescue StatusPage::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue StatusPage::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue StatusPage::Closed => e
        fail_with GRPC::FailedPrecondition, e.message, "incident_closed"
      end

      def staff(request) = { token: request.staff&.session_token.to_s, ip: request.staff&.ip }
      def time(unix) = unix.zero? ? nil : Time.at(unix)

      def component(found)
        days = found.days.map do |day|
          V1::StatusDay.new(day: day.day.iso8601, operational_seconds: day.operational_secs, degraded_seconds: day.degraded_secs,
                            outage_seconds: day.outage_secs)
        end
        V1::StatusComponent.new(name: found.name, level: found.level, since_unix: found.since.to_i, days:)
      end

      def incident(found)
        updates = found.updates.map do |said|
          V1::IncidentUpdate.new(id: said.id, stage: said.stage, body: said.body, created_at_unix: said.created_at.to_i)
        end
        times = { starts_at_unix: found.starts_at.to_i, ends_at_unix: found.ends_at.to_i,
                  resolved_at_unix: found.resolved_at.to_i }
        V1::Incident.new(**found.to_h.slice(:id, :kind, :title, :level, :stage, :components, :automatic), **times, updates:)
      end
    end
  end
end
