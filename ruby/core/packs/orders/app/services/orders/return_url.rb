# frozen_string_literal: true

require "uri"

module Orders
  # The page checkout sends the buyer to after paying. It becomes a link on
  # J-Wallet's own checkout, so only web addresses pass: https anywhere, http
  # for a developer's own machine, never javascript: or embedded credentials.
  module ReturnUrl
    MAX_LENGTH = 2048
    LOCAL_HOSTS = %w[localhost 127.0.0.1 [::1]].freeze

    module_function

    def validate!(url)
      return if url.empty?
      raise InvalidRequest, "return_url must be at most #{MAX_LENGTH} characters" if url.length > MAX_LENGTH
      raise InvalidRequest, "return_url must be an https URL (http is allowed for localhost)" unless allowed?(url)
    end

    def allowed?(url)
      uri = URI.parse(url)
      return false if uri.host.to_s.empty? || uri.userinfo

      uri.scheme == "https" || (uri.scheme == "http" && LOCAL_HOSTS.include?(uri.host))
    rescue URI::InvalidURIError
      false
    end
  end
end
