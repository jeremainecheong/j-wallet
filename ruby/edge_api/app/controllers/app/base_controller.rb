# frozen_string_literal: true

module App
  # The dashboard's own endpoints. Every action needs a team member's session
  # token as a bearer token; API keys do not work here. core checks the
  # member's role on each call, so controllers only pass on who is asking.
  #
  # A controller whose core call does not check roles itself can call
  # require_permission!("billing.manage") first.
  class BaseController < ActionController::API
    include ActionController::HttpAuthentication::Token::ControllerMethods
    include ApiErrors
    include SharedDemo::Controller

    V1 = Jwallet::Core::V1
    MOST_LOCATIONS = 200

    before_action :authenticate_member!
    # Nothing here may be cached by a proxy or a browser.
    after_action { response.headers["Cache-Control"] = "no-store" }

    private

    attr_reader :session_token, :team_session

    def authenticate_member!
      @session_token = authenticate_with_http_token { |token, _| token }
      unless TeamSessions.token?(@session_token)
        raise api_error(401, "authentication_error", "session_missing", "Sign in to continue.")
      end

      @team_session = TeamSessions.resolve(@session_token, fresh: !request.get?)
    end

    def accounts = CoreClient.accounts
    def deadline = CoreClient.deadline
    def user_id = team_session.user_id
    def organisation_id = params[:organisation_id].to_s
    def actor = V1::OrganisationActor.new(user_id:, organisation_id:)

    # Refuses unless the member's role in organisation_id has one of the
    # permissions. A manager (location.run) may be kept to some locations: pass
    # the organisation's within on to core.
    def require_permission!(*permissions)
      organisation = require_membership!
      return organisation if permissions.intersect?(organisation.permissions.to_a)

      raise api_error(403, "permission_error", "permission_denied",
                      "Your role does not allow this. Ask an owner or admin of your team.")
    end

    # The organisation, for something everyone on the team may see.
    def require_membership!
      accounts.get_profile(V1::UserRef.new(user_id:), deadline:).organisations.find { it.id == organisation_id } or
        raise api_error(404, "invalid_request_error", "resource_missing", "organisation not found")
    end

    # Which of the organisation's merchants a page is about: the one asked for
    # in merchant_id, or by default the live one, or the test one until live
    # payments open.
    def merchant_of(organisation)
      own = [organisation.test_merchant_id, organisation.live_merchant_id].compact_blank
      asked = string_param(:merchant_id).presence || (organisation.live_open ? own.last : own.first)
      return asked if own.include?(asked)

      raise api_error(404, "invalid_request_error", "resource_missing", "merchant not found", param: "merchant_id")
    end

    # Adds to the organisation's history. The change has gone through, so a
    # failure to note it only gets logged.
    def record(action, target: "")
      accounts.record_audit_event(V1::RecordAuditEventRequest.new(actor:, action:, target:, detail_json: "{}"), deadline:)
    rescue GRPC::BadStatus => e
      Rails.logger.error("action not recorded: #{action} user=#{user_id} #{e.class}")
    end

    # What the member may see of a list, each at the location the block names.
    def at_their_locations(organisation, rows)
      return rows if organisation.within.nil?

      rows.select { organisation.within.location_ids.include?(yield(it)) }
    end

    # Who a manager or cashier is: "locations" is a list of ids, or left out for everywhere.
    def location_limit
      given = params[:locations]
      V1::LocationLimit.new(location_ids: given.first(MOST_LOCATIONS).map(&:to_s)) if given.is_a?(Array)
    end

    def string_param(name) = params[name].is_a?(String) ? params[name] : ""

    # A whole number, 0 when left out. Core says which numbers make sense.
    def number(name, most: 1_000_000_000)
      value = params[name].presence or return 0
      number = Integer(value.to_s, 10, exception: false)
      return number if number&.between?(0, most)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} must be a whole number", param: name.to_s)
    end

    def list(data, has_more: false) = { object: "list", data:, has_more: }
  end
end
