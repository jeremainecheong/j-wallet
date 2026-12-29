# frozen_string_literal: true

module Mutations
  # Somebody ordered from a shop's online store: makes the order to pay, which
  # is then paid like any other. No account is needed.
  class PlaceStoreOrder < BaseMutation
    V1 = Jwallet::Core::V1

    description "Order ahead from a shop's online store. The answer's orderId is what to pay, within 15 minutes."

    argument :slug, String, required: true
    argument :lines, [Types::StoreOrderLineInput], required: true
    argument :total_minor, GraphQL::Types::BigInt, required: true, description: "What the page showed, tax included"
    argument :pickup_at, GraphQL::Types::ISO8601DateTime, required: false, description: "Null for as soon as possible"
    argument :customer, String, required: true, description: "The name to call out"
    argument :note, String, required: false
    argument :email, String, required: false, description: "Where to say it is ready, for someone without an account"
    argument :idempotency_key, String, required: true, description: "One per order; reuse it when retrying"

    field :store_order, Types::StoreOrderType
    field :errors, [Types::UserErrorType], null: false

    MAX_LINES = 40
    MAX_CHOICES = 120
    # Codes from core that the page answers in its own way: it shows what changed and lets them go on.
    REFUSALS = {
      "store_price_changed" => [:PRICE_CHANGED, "A price has changed since you opened this page. Have a look and order again."],
      "store_time_gone" => [:TIME_GONE, "That pickup time was just taken. Choose another."],
      "store_closed" => [:TIME_GONE, "The shop has just closed. Choose a later time."],
      "store_paused" => [:NOT_PAYABLE, "The shop is busy and not taking orders right now. Try again in a little while."]
    }.freeze

    def resolve(slug:, lines:, total_minor:, customer:, idempotency_key:, pickup_at: nil, note: "", email: "")
      open_wallet!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:INVALID, "Your basket cannot be ordered like this.") unless fits?(lines, total_minor)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:store_order)

      # Words a visitor to the shared demo types would greet the next one.
      customer, note, email = SharedDemo::REFERENCE, "", "" if SharedDemo.on? # rubocop:disable Style/ParallelAssignment
      request = V1::PlaceStoreOrderRequest.new(
        idempotency: V1::IdempotencyContext.new(actor: "store:#{slug.downcase}", key: idempotency_key), slug:,
        lines: lines.map { V1::TillSaleLine.new(item_id: it.item_id, choices: it.choices, quantity: it.quantity) },
        subtotal_minor: total_minor, pickup_at: pickup_at && Google::Protobuf::Timestamp.new(seconds: pickup_at.to_i),
        customer:, note: note.to_s, email: email.to_s, buyer_id: context[:buyer_id].to_s, follow_url: StoreLinks.order("")
      )
      { store_order: core.store.place_store_order(request, deadline: core_deadline), errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end

    private

    def fits?(lines, total)
      total.between?(1, 1_000_000) && lines.size.between?(1, MAX_LINES) &&
        lines.all? { it.quantity.between?(1, 99) && it.choices.size <= MAX_CHOICES }
    end

    def refused(error)
      case error
      when GRPC::NotFound then failure(:NOT_FOUND, "This store is not open any more.")
      when GRPC::InvalidArgument then failure(:INVALID, sentence(error.details))
      when GRPC::FailedPrecondition then closed(error)
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not reach the shop. Try again; you will not order twice.")
      else raise error
      end
    end

    def closed(error)
      code = error.metadata["error-code"]
      return failure(*REFUSALS[code]) if REFUSALS.key?(code)
      return failure(:SOLD_OUT, sentence(error.details)) if %w[store_sold_out store_item_gone].include?(code)

      failure(:NOT_PAYABLE, "The shop is not taking orders at the moment.")
    end

    def sentence(details) = "#{details.upcase_first}."

    def failure(code, message) = { store_order: nil, errors: [user_error(code.to_s, message)] }
  end
end
