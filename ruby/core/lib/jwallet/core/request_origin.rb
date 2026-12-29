# frozen_string_literal: true

require "grpc"
require_relative "../core"

module Jwallet
  module Core
    # Where the person behind a request is, for fraud checks. edge_api sends
    # keyed hashes of the address and the browser's id; core can compare them
    # and cannot read them. Requests without them (merchants' own servers,
    # workflows) simply have no origin.
    class RequestOrigin < GRPC::ServerInterceptor
      HEADERS = { address: "x-risk-address", device: "x-risk-device" }.freeze
      MAX_LENGTH = 64

      def request_response(call: nil, **, &)
        origin = HEADERS.transform_values { |name| call.metadata[name].to_s[0, MAX_LENGTH].then { it unless it.empty? } }
        ::Risk.with_origin(::Risk::Origin.new(**origin), &)
      end
    end
  end
end
