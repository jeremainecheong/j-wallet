# frozen_string_literal: true

# Support's side of the ops console: find a buyer or a shop, open them, and
# stop or allow one product. Only the web server calls these, with
# OPS_API_TOKEN and the operator's session (X-Ops-Session); core checks the
# session and the operator's role on every call and writes the audit log.
#
# A search is a POST so that what was typed, often somebody's name or address,
# stays out of URLs and the logs that keep them.
class OpsCustomersController < ApplicationController
  include WebServerOnly

  V1 = Jwallet::Core::V1
  SEARCHES_PER_MINUTE = 60

  rate_limit to: SEARCHES_PER_MINUTE, within: 1.minute, only: :search, name: "customer-search",
             by: -> { Digest::SHA256.hexdigest(session_token) },
             with: -> { refuse(:too_many_requests, "RATE_LIMITED", "That is a lot of searches. Wait a minute and try again.") }
  before_action :keep_shared_demo!, only: %i[stop allow]

  rescue_from GRPC::BadStatus, with: :core_refused

  def search
    found = call(:find_customers, V1::FindCustomersRequest.new(staff:, text: text(:text)))
    render json: { matches: found.matches.map { match(it) }, more: found.more }
  end

  def show = render(json: customer(call(:get_customer, V1::GetSupportCustomerRequest.new(staff:, customer: ref))))

  def stop
    request = V1::StopProductRequest.new(staff:, customer: ref, key: text(:key), product: text(:product), reason: text(:reason),
                                         note: text(:note, limit: 2_000))
    render json: customer(call(:stop_product, request))
  end

  def allow
    render json: customer(call(:allow_product, V1::AllowProductRequest.new(staff:, customer: ref, stop_id: text(:stop_id))))
  end

  private

  def call(name, request) = CoreClient.support.public_send(name, request, deadline: CoreClient.deadline)
  def session_token = OperatorSessions.text(request.headers["X-Ops-Session"])
  def staff = V1::StaffContext.new(session_token:, ip: client_ip)
  def ref = V1::CustomerRef.new(kind: text(:kind), id: text(:id))
  def text(name, limit: 500) = params[name].to_s.dup.force_encoding(Encoding::UTF_8).scrub[0, limit]

  def keep_shared_demo!
    refuse(:forbidden, "SHARED_DEMO", SharedDemo::MESSAGE) if SharedDemo.on?
  end

  def core_refused(error)
    case error
    when GRPC::Unauthenticated then refuse(:unauthorized, "OPERATOR_SESSION", "Sign in to continue.")
    when GRPC::PermissionDenied then refuse(:forbidden, "ROLE", "Your role can look, but not stop or allow anything.")
    when GRPC::NotFound then refuse(:not_found, "NOT_FOUND", "We could not find that customer.")
    when GRPC::InvalidArgument then refuse(:unprocessable_content, "INVALID", error.details.upcase_first)
    else
      Rails.logger.warn("support call failed: #{error.class}")
      refuse(:service_unavailable, "RETRY", "That did not go through. Try again.")
    end
  end

  def match(found)
    record = found.record && { type: found.record.type, id: found.record.id,
                               amount: found.record.amount && money(found.record.amount) }
    { kind: found.customer.kind, id: found.customer.id, **fields(found, :name, :email, :mode, :stopped, :matched_on), record: }
  end

  def customer(found)
    { kind: found.customer.kind, id: found.customer.id, joined_at: time(found.joined_at_unix),
      last_seen_at: time(found.last_seen_at_unix),
      **fields(found, :name, :email, :details_hidden, :may_act, :verification, :country, :mode),
      people: found.people.map { fields(it, :name, :email, :role) },
      balances: found.balances.map { { bucket: it.bucket, **money(it.amount) } },
      products: found.products.map { product(it) } }
  end

  def product(found)
    stops = found.stops.map { { **fields(it, :id, :reason, :note, :stopped_by), stopped_at: time(it.stopped_at_unix) } }
    { product: found.product, allowed: found.allowed, reasons: found.reasons.to_a, stops: }
  end

  # to_h leaves out what is empty or false; the console expects every field.
  def fields(message, *names) = names.to_h { [it, message[it.to_s]] }

  # A string, like every amount the console reads, so no digit is lost in JavaScript.
  def money(amount) = { amount_minor: amount.amount_minor.to_s, currency: amount.currency }
  def time(unix) = unix.zero? ? nil : Time.at(unix).utc.iso8601
end
