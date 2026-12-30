# frozen_string_literal: true

require "ipaddr"

module Jwallet
  module Demo
    # Who counts as one visitor, for limits. One subscriber usually holds a
    # whole IPv6 /64, so it is one address, as in edge_api's CallerAddress.
    module Visitor
      module_function

      def group(address)
        ip = IPAddr.new(address)
        ip = ip.native if ip.ipv4_mapped?
        ip.ipv6? ? ip.mask(64).to_s : ip.to_s
      rescue IPAddr::Error
        "unknown"
      end
    end
  end
end
