# frozen_string_literal: true

# For the ops console's REST controllers: who is asking, and core's refusals
# in words. Core checks the operator's session and role on every call.
module OpsWriting
  extend ActiveSupport::Concern
  include WebServerOnly

  V1 = Jwallet::Core::V1
  # Used where the controller has no better words (its WORDS, by the same keys).
  WORDS = { role: "Your role can look, but not write here.", missing: "We could not find that.",
            closed: "This is already over.", retry: "That did not go through. Try again." }.freeze

  included do
    before_action :keep_shared_demo!, unless: -> { request.get? }
    rescue_from GRPC::BadStatus, with: :core_refused
  end

  private

  def staff = V1::StaffContext.new(session_token: OperatorSessions.text(request.headers["X-Ops-Session"]), ip: client_ip)
  def text(name, limit: 4_100) = params[name].to_s.dup.force_encoding(Encoding::UTF_8).scrub[0, limit]
  def time(unix) = unix.zero? ? nil : Time.at(unix).utc.iso8601

  def keep_shared_demo!
    refuse(:forbidden, "SHARED_DEMO", SharedDemo::MESSAGE) if SharedDemo.on?
  end

  def core_refused(error)
    words = WORDS.merge(self.class::WORDS)
    case error
    when GRPC::Unauthenticated then refuse(:unauthorized, "OPERATOR_SESSION", "Sign in to continue.")
    when GRPC::PermissionDenied then refuse(:forbidden, "ROLE", words[:role])
    when GRPC::NotFound then refuse(:not_found, "NOT_FOUND", words[:missing])
    when GRPC::FailedPrecondition then refuse(:conflict, "CLOSED", words[:closed])
    when GRPC::ResourceExhausted then refuse(:too_many_requests, "TOO_MANY", error.details.upcase_first)
    when GRPC::InvalidArgument then refuse(:unprocessable_content, "INVALID", error.details.upcase_first)
    else
      Rails.logger.warn("#{controller_name} call failed: #{error.class}")
      refuse(:service_unavailable, "RETRY", words[:retry])
    end
  end
end
