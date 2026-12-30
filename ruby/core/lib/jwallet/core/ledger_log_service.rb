# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the sealed log (packs/ledger_log) and receipts from it (packs/receipts).
    class LedgerLogService < Jwallet::Core::V1::LedgerLogService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_ledger_log(_request, _call)
        handle do
          head = ::LedgerLog.head(@db) or raise ::LedgerLog::NotFound, "nothing is sealed yet"
          V1::LedgerLog.new(
            origin: head.origin, size: head.size, checkpoint: head.note, public_key: String.new(head.public_key),
            opened_at_unix: head.opened_at.to_i, sealed_at_unix: head.sealed_at.to_i,
            ended: ::LedgerLog.ended(@db).map { ended(it) }, publications: ::LedgerLog.publications(@db).map { publication(it) }
          )
        end
      end

      def get_ledger_log_proof(request, _call)
        handle do
          path = ::LedgerLog.consistency(@db, **request.to_h.slice(:origin, :earlier, :size))
          V1::LedgerLogProof.new(path: path.map { String.new(it) })
        end
      end

      def get_receipt(request, _call) = handle { V1::Receipt.new(receipt: receipt(request).to_s) }

      private

      def receipt(request)
        order_id, journal_id, buyer_id, merchant_id = %w[order_id journal_id buyer_id merchant_id].map { request[it] }
        return ::Receipts.for_shop(@db, order_id:, merchant_id:) unless merchant_id.empty?
        raise ArgumentError, "say who reads the receipt" if buyer_id.empty? && !request.guest
        return ::Receipts.for_payer(@db, order_id:, buyer_id: buyer_id.empty? ? nil : buyer_id) unless order_id.empty?

        ::Receipts.for_wallet(@db, journal_id:, buyer_id:)
      end

      def ended(log) = V1::EndedLedgerLog.new(**log.slice(:origin, :reason), ended_at_unix: log[:ended_at].to_i)

      def publication(row)
        V1::LedgerLogPublication.new(**row.slice(:place, :size, :reference), published_at_unix: row[:published_at].to_i)
      end
    end
  end
end
