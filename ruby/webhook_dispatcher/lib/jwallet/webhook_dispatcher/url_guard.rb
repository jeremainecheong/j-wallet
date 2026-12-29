# frozen_string_literal: true

require "ipaddr"
require "socket"
require "uri"

module Jwallet
  module WebhookDispatcher
    # Merchant URLs are untrusted input. Without a check, a merchant could
    # point an endpoint at an internal service (the database console, cloud
    # metadata at 169.254.169.254) and read the responses in delivery logs.
    #
    # The host is resolved once, every address is checked, and the request is
    # then sent to the checked address, so a DNS answer that changes between
    # check and connect cannot slip past.
    module UrlGuard
      class Rejected < StandardError; end

      # The last line is IPv6 that carries an IPv4 address inside (NAT64,
      # Teredo, 6to4), which would otherwise reach the ranges above.
      BLOCKED = %w[
        0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
        192.0.0.0/24 192.0.2.0/24 192.88.99.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24
        224.0.0.0/4 240.0.0.0/4
        ::/96 100::/64 2001:db8::/32 fc00::/7 fe80::/10 fec0::/10 ff00::/8
        64:ff9b::/96 64:ff9b:1::/48 2001::/32 2002::/16
      ].map { |cidr| IPAddr.new(cidr) }.freeze

      module_function

      # Checks the URL's form only; used when an endpoint is registered.
      def parse!(url, allow_http: false)
        uri = URI.parse(url.to_s)
        schemes = allow_http ? %w[https http] : %w[https]
        raise Rejected, "URL scheme must be #{schemes.join(' or ')}" unless schemes.include?(uri.scheme)
        raise Rejected, "URL must have a host" if uri.host.to_s.empty?
        raise Rejected, "URL must not contain credentials" if uri.userinfo

        uri
      rescue URI::InvalidURIError => e
        raise Rejected, "invalid URL: #{e.message}"
      end

      # Resolves the host and returns the address to connect to.
      def resolve!(uri, allow_private: false, resolver: method(:addresses))
        ips = resolver.call(uri.host)
        raise Rejected, "#{uri.host} does not resolve" if ips.empty?

        unless allow_private
          blocked = ips.find { |ip| blocked?(ip) }
          raise Rejected, "#{uri.host} resolves to a non-public address #{blocked}" if blocked
        end
        ips.first
      end

      def blocked?(ip)
        addr = IPAddr.new(ip)
        addr = addr.native if addr.ipv4_mapped?
        BLOCKED.any? { |range| range.family == addr.family && range.include?(addr) }
      end

      def addresses(host)
        Addrinfo.getaddrinfo(host, nil, nil, :STREAM).map(&:ip_address).uniq
      rescue SocketError
        []
      end
    end
  end
end
