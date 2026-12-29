# frozen_string_literal: true

# POST /ops/session signs an operator in; DELETE /ops/session (with
# X-Ops-Session) signs them out. Only the web server calls these, with
# OPS_API_TOKEN, and it passes the browser's address in X-Client-Ip.
class OperatorSessionsController < ApplicationController
  V1 = Jwallet::Core::V1
  ATTEMPTS_PER_ADDRESS = 20

  before_action :require_web_server!
  rate_limit to: ATTEMPTS_PER_ADDRESS, within: 15.minutes, only: :create, by: -> { client_ip }, name: "operator-sign-in",
             with: -> { refuse(:too_many_requests, "RATE_LIMITED", "Too many attempts. Wait a few minutes and try again.") }

  def create
    request = V1::SignInOperatorRequest.new(email: field(:email), password: field(:password), code: field(:code), ip: client_ip)
    session = CoreClient.operators.sign_in_operator(request, deadline: CoreClient.deadline)
    render json: { token: session.token, expires_at: session.expires_at_unix }, status: :created
  rescue GRPC::Unauthenticated
    refuse(:unauthorized, "REFUSED", "That email, password or code is not right.")
  rescue GRPC::Unavailable, GRPC::DeadlineExceeded
    refuse(:service_unavailable, "RETRY", "We could not sign you in. Try again.")
  end

  def destroy
    token = OperatorSessions.text(request.headers["X-Ops-Session"])
    CoreClient.operators.sign_out_operator(V1::SignOutOperatorRequest.new(token:, ip: client_ip), deadline: CoreClient.deadline)
    head :no_content
  rescue GRPC::Unavailable, GRPC::DeadlineExceeded
    refuse(:service_unavailable, "RETRY", "We could not sign you out. Try again.")
  end

  private

  def require_web_server!
    expected = ENV.fetch("OPS_API_TOKEN", "")
    presented = request.authorization.to_s.delete_prefix("Bearer ")
    return if expected.present? && ActiveSupport::SecurityUtils.secure_compare(presented, expected)

    refuse(:unauthorized, "UNAUTHORIZED", "unauthorized")
  end

  def field(name) = OperatorSessions.text(params[name])
  def client_ip = OperatorSessions.text(request.headers["X-Client-Ip"])

  def refuse(status, code, message) = render(json: { error: { code:, message: } }, status:)
end
