# frozen_string_literal: true

require "time"
require_relative "notifications/gift_cards"
require_relative "notifications/invoice_news"
require_relative "notifications/merchants"
require_relative "notifications/pickups"
require_relative "notifications/purchases"
require_relative "notifications/savings"
require_relative "notifications/wallets"

module Jwallet
  module Mailer
    # Turns an outbox event into the emails it calls for. The event only says
    # which record changed; names, cards and addresses are read here. Emails
    # are keyed by that record, so an event read twice queues nothing new.
    #
    # Each subject has a module here with its own HANDLERS (event type to the
    # method that writes the emails). A new email goes into one of those.
    class Notifications
      SUBJECTS = [Purchases, GiftCards, Pickups, Wallets, Savings, Merchants, InvoiceNews].freeze
      SUBJECTS.each { include it }
      HANDLERS = SUBJECTS.map { it::HANDLERS }.reduce(:merge).freeze

      # A consumer that starts late, or replays the topic, must not mail
      # people about last month.
      MAX_AGE = 24 * 60 * 60

      def initialize(db, clock: -> { Time.now })
        @db = db
        @clock = clock
      end

      # event: the outbox row as published, {"event_type", "payload", "created_at"}.
      # Returns how many emails were queued.
      def call(event)
        handler = HANDLERS[event["event_type"]]
        return 0 unless handler

        at = Time.parse(event.fetch("created_at").to_s)
        return 0 if @clock.call - at > MAX_AGE

        payload = event.fetch("payload")
        payload = JSON.parse(payload) if payload.is_a?(String)
        Jwallet::Shared::Db.transaction(@db) { Array(send(handler, payload, at.utc.iso8601)).compact.size }
      end

      private

      def to_buyer(buyer_id, template, dedupe_key, secrets: {}, **data)
        email = Contacts.buyer_email(@db, buyer_id) or return
        Queue.enqueue(@db, template:, to: email, dedupe_key:, owner: "buyer:#{buyer_id}", data:, secrets:)
      end

      def amount(payload) = { amount_minor: payload.fetch("amount_minor"), currency: payload.fetch("currency") }

      def wallet_owner(wallet_id) = @db[Sequel[:wallet][:wallets]].where(id: wallet_id).get(:owner_id)
    end
  end
end
