# frozen_string_literal: true

# For the ops console's endpoints, which only our web server may call. It
# proves itself with OPS_API_TOKEN and passes the browser's address in
# X-Client-Ip. Nobody gets in while no token is configured.
module WebServerOnly
  extend ActiveSupport::Concern

  included { before_action :require_web_server! }

  private

  def require_web_server!
    expected = ENV.fetch("OPS_API_TOKEN", "")
    presented = request.authorization.to_s.delete_prefix("Bearer ")
    return if expected.present? && ActiveSupport::SecurityUtils.secure_compare(presented, expected)

    refuse(:unauthorized, "UNAUTHORIZED", "unauthorized")
  end

  def client_ip = OperatorSessions.text(request.headers["X-Client-Ip"])
  def refuse(status, code, message) = render(json: { error: { code:, message: } }, status:)
end
