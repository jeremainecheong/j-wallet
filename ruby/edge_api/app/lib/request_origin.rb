# frozen_string_literal: true

require "openssl"

# Where a buyer's request came from, for core's fraud checks: the address and
# the browser. Core gets keyed hashes, enough to see that two requests came
# from the same place and useless for finding out which place that is.
#
# The browser is known by a random id our web server keeps in a cookie and
# passes on. Like the address, it counts only when the web server sends it.
class RequestOrigin < ActiveSupport::CurrentAttributes
  attribute :address, :device

  # Adds the origin of the request being handled to every call to core.
  class Sender < GRPC::ClientInterceptor
    def request_response(metadata: nil, **)
      metadata["x-risk-address"] = RequestOrigin.address if RequestOrigin.address
      metadata["x-risk-device"] = RequestOrigin.device if RequestOrigin.device
      yield
    end
  end

  def read(request, address)
    self.address = digest("address", CallerAddress.group(address))
    device = request.headers["X-Client-Device"].to_s if CallerAddress.web_server?(request)
    self.device = digest("device", device) if device&.match?(/\A[\w-]{16,64}\z/)
  end

  private

  def digest(kind, value) = OpenSSL::HMAC.hexdigest("SHA256", key, "#{kind}:#{value}")[0, 32]
  def key = Rails.application.key_generator.generate_key("fraud checks: request origin", 32)
end
