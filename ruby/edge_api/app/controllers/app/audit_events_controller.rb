# frozen_string_literal: true

module App
  # GET /app/organisations/:organisation_id/audit_events?limit=50&before=<id>
  class AuditEventsController < BaseController
    def index
      limit = Integer(params[:limit].presence || "50", 10, exception: false)
      unless limit&.between?(1, 100)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "limit must be between 1 and 100", param: "limit")
      end

      page = accounts.list_audit_events(V1::ListAuditEventsRequest.new(actor:, limit:, before: string_param(:before)), deadline:)
      render json: list(page.events.map { TeamPresenter.audit_event(it) }, has_more: page.has_more)
    end
  end
end
