# frozen_string_literal: true

require "grpc"
require_relative "../core"

module Jwallet
  module Core
    # Sends a request that came to the wrong cell to the right one: the answer
    # is FAILED_PRECONDITION with the cell's name, and the caller's stub
    # (CoreStub::Cells) asks there. It also keeps count of who waits for another
    # cell (Placement.request). Without cells it does nothing.
    #
    # A wallet that has paid here has a stand-in here, with a balance of zero.
    # This keeps every call from taking that for the real one, whoever wrote the call.
    class RightCell < GRPC::ServerInterceptor
      WALLETS = %w[wallet_id from_wallet_id to_wallet_id].freeze
      # Placement finds the shop for these, wherever it is. Everything else
      # about a shop is kept in the cell it was made in.
      ANYWHERE = %i[create_order get_order list_orders pay_with_wallet create_refund get_refund list_refunds
                    get_merchant_balances].freeze

      def request_response(request: nil, method: nil, **)
        return yield unless Placement::Clusters.cells?

        Placement.request do
          # No request: the caller gave up before it arrived.
          check(request, method&.name) if request
          yield
        end
      rescue Placement::WrongCell => e
        raise GRPC::FailedPrecondition.new(e.message, { "error-code" => "wrong_cell", "cell" => e.cell })
      end

      private

      def check(request, name)
        fields = request.class.descriptor
        ids = WALLETS.filter_map { request[it] if fields.lookup(it) }.reject(&:empty?)
        ids.each { Placement.check_wallet!(Core.db, it) }
        return if ANYWHERE.include?(name) || !fields.lookup("merchant_id")

        Placement.check_shop!(Core.db, request["merchant_id"])
      end
    end
  end
end
