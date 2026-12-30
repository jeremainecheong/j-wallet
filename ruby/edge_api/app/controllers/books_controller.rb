# frozen_string_literal: true

require "base64"

# The sealed record of every payment, for anyone who wants to keep an eye on
# it: its newest checkpoint, and proof that it begins with an earlier one.
# Nothing here is about a payment or a person.
class BooksController < ApplicationController
  FRESH = 5.seconds
  # What was proved once stays proved.
  PROOF_KEPT = 1.day
  PATIENCE = 3

  def show
    response.headers["cache-control"] = "public, max-age=#{FRESH.to_i}"
    render json: Rails.cache.fetch("books", expires_in: FRESH, race_condition_ttl: 5.seconds) { record }
  rescue GRPC::NotFound
    render json: { error: { code: "resource_missing", message: "nothing is sealed yet" } }, status: :not_found
  end

  def proof
    origin = params[:origin].to_s
    earlier, size = %i[earlier size].map { Integer(params[it].to_s, 10, exception: false).to_i }
    request = PB::GetLedgerLogProofRequest.new(origin:, earlier:, size:)
    path = CoreClient.ledger_log.get_ledger_log_proof(request, deadline:).path
    response.headers["cache-control"] = "public, max-age=#{PROOF_KEPT.to_i}, immutable"
    render json: { path: path.map { Base64.strict_encode64(it) } }
  rescue GRPC::NotFound, GRPC::InvalidArgument, RangeError => e
    render json: { error: { code: "resource_missing", message: e.is_a?(RangeError) ? "no such size" : e.details } },
           status: :not_found
  end

  private

  PB = Jwallet::Core::V1
  private_constant :PB

  def deadline = Time.now + PATIENCE

  def record
    log = CoreClient.ledger_log.get_ledger_log(PB::GetLedgerLogRequest.new, deadline:)
    { origin: log.origin, size: log.size, checkpoint: log.checkpoint, public_key: Base64.strict_encode64(log.public_key),
      opened_at: at(log.opened_at_unix), sealed_at: at(log.sealed_at_unix),
      ended: log.ended.map { { origin: it.origin, reason: it.reason, ended_at: at(it.ended_at_unix) } },
      publications: log.publications.map { publication(it) } }
  end

  def publication(one)
    { place: one.place.downcase, size: one.size, reference: one.reference, published_at: at(one.published_at_unix) }
  end

  def at(unix) = Time.at(unix).utc.iso8601
end
