# frozen_string_literal: true

module Customers
  # The regular round: one shop per call, those with something to send.
  class Rounds
    BATCHES = 20

    def initialize(db) = @db = db

    def call(after)
      name_shops if after.to_s.empty?
      at_work = @db[CAMPAIGNS].exclude(status: "DONE")
      at_work = at_work.where { merchant_id > after } unless after.to_s.empty?
      merchant_id = at_work.order(:merchant_id).get(:merchant_id) or return { sent: 0, next_merchant_id: nil }

      # Customers who came back this morning must not hear that they are missed.
      sent = Customers.sync(@db, merchant_id:) ? deliver(merchant_id) : 0
      { sent:, next_merchant_id: merchant_id }
    end

    private

    # Refunds written by a core from before they named their shop, which can
    # still run for a moment while a new version is rolled out.
    def name_shops
      @db[Refunds::TABLE].where(merchant_id: nil).where(Sequel.lit("created_at > now() - INTERVAL '1 day'"))
                         .update(merchant_id: @db[Payments::TABLE].where(id: Sequel[Refunds::TABLE][:payment_id]).select(:merchant_id))
    end

    def deliver(merchant_id)
      ids = @db[CAMPAIGNS].where(merchant_id:).exclude(status: "DONE").order(:created_at).select_map(:id)
      ids.sum do |id|
        delivery = Delivery.new(@db, id)
        total = 0
        BATCHES.times do
          sent = delivery.batch
          total += sent
          break if sent.zero?
        end
        total
      end
    end
  end
end
