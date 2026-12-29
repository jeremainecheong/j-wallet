# frozen_string_literal: true

module Mutations
  # Plans a payment to a person or into a pot.
  class CreateSchedule < ScheduleMutation
    include Recipients

    description "Plan a payment to another buyer or into a savings pot, once or again and again"

    argument :to_email, String, required: false, description: "The recipient's sign-in email"
    argument :to_buyer_id, ID, required: false, description: "The recipient's buyer id"
    argument :pot_id, ID, required: false, description: "One of the buyer's own pots; give this, toEmail or toBuyerId"
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "In cents"
    argument :note, String, required: false, description: "Up to 80 characters; the recipient reads it"
    argument :every, Types::ScheduleEveryEnum, required: true
    argument :first_on, GraphQL::Types::ISO8601Date, required: true, description: "Today or later"
    argument :until_on, GraphQL::Types::ISO8601Date, required: false, description: "The last date it may happen"
    argument :time_zone, String, required: true, description: 'Such as "Asia/Singapore"; money moves at 9 in the morning there'
    argument :idempotency_key, String,
             required: true, description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    def resolve(amount_minor:, every:, first_on:, time_zone:, idempotency_key:, pot_id: nil, to_email: nil, to_buyer_id: nil,
                note: nil, until_on: nil)
      answering do
        raise Wallets::Invalid, "idempotency_key must be 1 to 255 characters" unless idempotency_key.length.between?(1, 255)

        to_wallet_id = pot_id ? nil : wallet_of(find_recipient(to_email:, to_buyer_id:))
        core.schedules.create_schedule(Jwallet::Core::V1::CreateScheduleRequest.new(
                                         idempotency: { actor: "buyer:#{buyer_id!}", key: idempotency_key }, wallet_id:,
                                         to_wallet_id:, pot_id:, amount: Wallets.money!(amount_minor, CURRENCY),
                                         note: note.to_s, every: :"SCHEDULE_EVERY_#{every}", first_on: first_on.iso8601,
                                         until_on: until_on&.iso8601.to_s, time_zone:
                                       ), deadline: core_deadline)
      end
    end

    private

    def wallet_of(buyer) = Checkout.wallet_id(core, buyer_id: buyer, currency: CURRENCY, deadline: core_deadline)
  end
end
