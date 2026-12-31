# frozen_string_literal: true

module Features
  # Every feature that has a switch.
  module Catalog
    # percentage: the share of shops that have it until staff say otherwise. A
    #   new feature starts at 0; one that shops already use starts at 100.
    # off: what stops when it is off, and what goes on, for whoever is about to
    #   press the button.
    # inside: how the work is done rather than what a shop can do. Shops are not told.
    Feature = Data.define(:key, :name, :about, :off, :percentage, :inside) do
      def initialize(percentage: 0, inside: false, **) = super
    end

    ALL = [
      { key: "deals", name: "Prepaid deals", percentage: 100,
        about: "Customers pay $50 and get $55 to spend at the shop.",
        off: "Nobody can buy a deal. What customers already hold can still be spent and refunded." },
      { key: "gift_cards", name: "Gift cards", percentage: 100,
        about: "A page that sells gift cards for the shop.",
        off: "Nobody can buy a card. Cards already sold can still be opened, spent and refunded." },
      { key: "discounts", name: "Discount codes", percentage: 100,
        about: "Codes that take something off the price at checkout.",
        off: "No code can be made or typed in. An order that already has one keeps its price." },
      { key: "subscriptions", name: "Subscriptions", percentage: 100,
        about: "Plans that renew by themselves, such as ten classes a month.",
        off: "Nobody can join or switch plans. Members keep what they have, renew, and can leave." },
      { key: "online_store", name: "Online stores", percentage: 100,
        about: "Customers order ahead from the shop's own page.",
        off: "The store page says it is not taking orders. Orders already placed go on." },
      { key: "invoices", name: "Invoices and quotes", percentage: 100,
        about: "The shop asks a named customer to pay by a day it chooses.",
        off: "None can be started or sent. Those already sent can still be paid and answered." },
      { key: "customer_messages", name: "Customer messages", percentage: 100,
        about: "Emails a shop sends to customers who agreed to get them.",
        off: "Nothing new is sent, by hand or by itself. What was under way waits." },
      { key: "instant_payouts", name: "Instant payouts", percentage: 100,
        about: "The shop's balance reaches its bank within minutes, for a fee.",
        off: "Only standard payouts, which are free. Instant ones already sent arrive." },
      { key: "shared_payments", name: "Shared payment batches", percentage: 100, inside: true,
        about: "Payments that arrive together are saved together, which is several times faster.",
        off: "Every payment and order is saved on its own. Nothing else changes, but fewer fit in a second." }
    ].map { Feature.new(**it) }.freeze
    BY_KEY = ALL.to_h { [it.key, it] }.freeze

    module_function

    # A name that is not listed is a mistake in the code, never an answer.
    def fetch(key) = BY_KEY.fetch(key)

    def find!(key) = BY_KEY[key] || raise(NotFound, "there is no feature called #{key}")
  end
end
