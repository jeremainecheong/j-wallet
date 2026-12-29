# frozen_string_literal: true

require "ipaddr"

# The address a request really came from, for limits. The browser talks to
# our web server, so its requests all arrive from one address; that server
# passes the browser's own address in X-Client-Ip, and proves who it is with
# X-Web-Token (OPS_API_TOKEN, the secret the two share). Anyone else's
# X-Client-Ip is ignored.
module CallerAddress
  module_function

  def web_server?(request)
    expected = ENV.fetch("OPS_API_TOKEN", "")
    expected.present? && ActiveSupport::SecurityUtils.secure_compare(request.headers["X-Web-Token"].to_s, expected)
  end

  def of(request)
    forwarded = request.headers["X-Client-Ip"].to_s if web_server?(request)
    forwarded.presence || request.remote_ip.to_s
  end

  # One subscriber usually holds a whole IPv6 /64, so it counts as one address.
  def group(address)
    ip = IPAddr.new(address)
    ip = ip.native if ip.ipv4_mapped?
    ip.ipv6? ? ip.mask(64).to_s : ip.to_s
  rescue IPAddr::Error
    "unknown"
  end
end
