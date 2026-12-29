# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # Fern & Field also sells to offices and parties, and bills them. Most pay;
    # the visitor finds two late, a deposit, a few quotes and an unfinished draft.
    #
    # days_left: days before the end it is written; due: days to pay, or how long a quote stays open
    # steps:     what comes of it, as [days later, what, detail]. On the day itself they can only look
    module Bills
      SHOP = "fern-and-field"
      ADDRESS = "14 Orchard Row\nPortland, OR 97209"
      NOTE = "Thank you for your business. Questions? hello@fern-and-field.example"
      HOUR = 10
      REMIND_HOUR = 9

      PIKE = { to: "Harbour & Pike Architects", email: "accounts@harbour-pike.example", address: "Level 3, 80 Quay Street",
               due: 14 }.freeze
      LARKFIELD = { to: "Larkfield School", email: "office@larkfield.example", address: "2 Larkfield Road", due: 30 }.freeze
      TILBURY = { to: "Tilbury Studio", email: "studio@tilbury.example", address: "The Old Laundry, Mill Lane", due: 14 }.freeze
      BEANS = [["Office box, 3 kg", 2, 94_50], ["Grinder service", 1, 45_00]].freeze
      INES = Catalog::INES

      PLANS = [
        *[158, 128, 98, 68, 38].map { |days_left| { **PIKE, days_left:, lines: BEANS, steps: [[0, :look], [4, :pay]] } },
        { **PIKE, days_left: 8, lines: BEANS, steps: [[0, :look]] },
        *[150, 90].map do |days_left|
          { **LARKFIELD, days_left:, lines: [["Staff room beans, 1 kg", 6, 34_00]], steps: [[1, :look], [21, :bank, "CHEQUE"]] }
        end,
        { **LARKFIELD, days_left: 27, lines: [["Staff room beans, 1 kg", 6, 34_00]], steps: [[1, :look]] },
        { to: "Orla Penrose", email: "orla@penrose.example", days_left: 74, due: 30, deposit: 400_00,
          lines: [["Coffee cart, half day", 1, 850_00], ["Barista", 5.5, 38_00], ["Pastries for sixty", 60, 3_25]],
          steps: [[0, :look], [1, :pay, 400_00], [26, :bank, "BANK_TRANSFER"]] },
        { to: "Ashdene Community Hall", email: "hall@ashdene.example", days_left: 56, due: 14,
          lines: [["Urn hire, weekend", 1, 60_00], ["Batch brew, litre", 20, 6_50]],
          steps: [[1, :look], [2, :pay], [5, :refund, 60_00]] },
        { to: "Quayside Runners", email: "club@quayside.example", days_left: 47, due: 14,
          lines: [["Cold brew, case of 24", 3, 72_00]], steps: [[2, :cancel]] },
        { **TILBURY, days_left: 43, lines: [["Beans for the studio, monthly", 1, 128_00], ["Oat milk, case", 2, 21_00]],
                     steps: [[1, :look], [16, :pay]] },
        { **TILBURY, days_left: 36,
                     lines: [["Espresso machine rental, month", 1, 240_00], ["Beans for the studio, monthly", 1, 128_00]],
                     steps: [[1, :look]] },
        { to: "Juno Hartley", email: "juno@hartley.example", days_left: 23, due: 14, parts: true,
          lines: [["Barista course, four evenings", 1, 380_00]], steps: [[0, :look], [1, :pay, 120_00], [12, :pay, 100_00]] },
        { to: INES.name, email: INES.email, days_left: 11, due: 14, deposit: 120_00,
          lines: [["Coffee cart for a garden party", 1, 320_00], ["Cardamom buns", 30, 3_50]],
          steps: [[0, :look], [1, :pay, 120_00]] },
        { to: "Marlow & Finch Solicitors", email: "reception@marlow-finch.example", days_left: 1, due: 14,
          lines: [["Meeting room coffee, weekly", 4, 58_00]], steps: [] },
        { to: "Foxglove Weddings", email: "hello@foxglove.example", days_left: 0, due: 30, draft: true, deposit: 300_00,
          lines: [["Coffee cart, full day", 1, 145_000], ["Barista", 9, 38_00]], steps: [] },

        { kind: "QUOTE", to: "Greyfriars Theatre", email: "house@greyfriars.example", days_left: 62, due: 14, due_days: 14,
          lines: [["Interval coffee, per night", 12, 95_00]], steps: [[1, :look], [3, :accept, "Tobin Marsh"], [9, :pay]] },
        { kind: "QUOTE", to: "Pemberton Labs", email: "ops@pemberton.example", days_left: 40, due: 14, due_days: 30,
          lines: [["Espresso machine rental, month", 12, 240_00]], steps: [[2, :look], [6, :decline]] },
        { kind: "QUOTE", to: "Wrenfield Farm Shop", email: "shop@wrenfield.example", days_left: 33, due: 14, due_days: 14,
          lines: [["Ember espresso, 500 g, trade", 40, 13_50]], steps: [[4, :look]] },
        { kind: "QUOTE", to: "Halden Rowing Club", email: "club@halden.example", days_left: 5, due: 21, due_days: 14,
          deposit: 250_00, lines: [["Regatta coffee stand, two days", 1, 980_00], ["Barista", 14, 38_00]], steps: [[1, :look]] },
        { kind: "QUOTE", to: "Bluebell Nursery", email: "hello@bluebell.example", days_left: 3, due: 14, due_days: 14,
          lines: [["Parents' morning, coffee for forty", 1, 210_00]], steps: [[0, :look], [1, :accept, "Cass Ellery"]] }
      ].freeze

      # Works out each reminder still to come, now that every date is where it belongs.
      def self.plan_reminders(db)
        db[::Invoices::TABLE].where(kind: "INVOICE", cancelled_at: nil, paid_at: nil).exclude(sent_at: nil).all.each do |row|
          Jwallet::Shared::Db.transaction(db) { ::Invoices::Reminders.plan!(db, row) }
        end
      end

      # Puts them on the builder's agenda and plays each one.
      class Clerk
        def initialize(builder, actions, script)
          @builder = builder
          @actions = actions
          @db = actions.db
          @script = script
        end

        def plan(day)
          @builder.later(day, HOUR - 1, SHOP) { set_up } if day == 1
          PLANS.each do |plan|
            next unless day.positive? && day == @script.days - plan[:days_left]

            # Today's was written before the visitor arrived, whatever the time.
            hour = plan[:days_left].zero? ? 0 : HOUR
            @builder.later(day, hour, SHOP) { write(plan, day) }
          end
        end

        private

        def set_up
          ::Invoices.save_settings(@db, merchant_id:, address: ADDRESS, note: NOTE, due_days: 14, remind: true)
        end

        def write(plan, day)
          due_on = today + plan[:due]
          written = fields(plan, [due_on, Date.today + 1].max)
          id = ::Invoices.create(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, merchant_id:,
                                      kind: plan.fetch(:kind, "INVOICE"), fields: written, created_by: owner)
          return if plan[:draft]

          Timeline.pass(240)
          code = ::Invoices.send_out(@db, merchant_id:, id:)[:code]
          date(id, due_on)
          remind_later(id, day, plan[:due]) unless plan[:kind] == "QUOTE"
          bill = { plan:, id:, code: }
          plan[:steps].each { |wait, what, detail| wait.zero? ? look_now(bill) : step(day + wait, bill, what, detail) }
        end

        def fields(plan, due_on)
          { customer_name: plan[:to], customer_email: plan[:email], customer_address: plan.fetch(:address, ""), note: NOTE,
            lines: plan[:lines].map { |name, quantity, price| { name:, quantity: quantity.to_s, price: } },
            deposit: plan[:deposit], part_payments: plan.fetch(:parts, false), due_on: due_on.iso8601, due_days: plan[:due_days] }
        end

        # Core counts days from the real today, so the story's own are put in place at once.
        def date(id, due_on)
          Jwallet::Shared::Db.transaction(@db) { @db[::Invoices::TABLE].where(id:).update(issued_on: today, due_on:) }
        end

        # The day it is written is being played already, so nothing more goes on its agenda.
        def look_now(bill)
          Timeline.pass(1_800)
          look(bill)
        end

        def step(day, bill, what, detail)
          lane = bill[:plan][:to] == INES.name ? INES.slug : SHOP
          @builder.later(day, HOUR + 1, lane) do
            case what
            when :look then look(bill)
            when :pay then bill[:sale] = pay(bill, detail)
            when :refund then @actions.refund(bill[:sale], detail, "Urn was not needed")
            when :bank then record(bill, detail)
            when :cancel then ::Invoices.cancel(@db, merchant_id:, id: bill[:id])
            when :accept then accept(bill, detail, day)
            when :decline then answer(bill) { ::Invoices::Customer.decline(@db, code: bill[:code]) }
            end
          end
        end

        def look(bill) = Jwallet::Shared::Db.transaction(@db) { ::Invoices::Customer.resolve(@db, code: bill[:code]) }

        def pay(bill, amount)
          shop = Catalog.shop(SHOP)
          amount ||= ::InvoiceBalance.remaining(invoice(bill[:id]))
          order = ::Invoices::Customer.open_order(@db, code: bill[:code], amount:)
          item = order[:merchant_reference]
          return @actions.pay(shop, INES, item, order[:id], amount, from_wallet: 0) if bill[:plan][:to] == INES.name

          @actions.pay_as_guest(shop, item, order[:id], amount, "pm_card_visa")
        end

        def record(bill, method)
          left = ::InvoiceBalance.remaining(invoice(bill[:id]))
          ::Invoices::Elsewhere.record(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, merchant_id:, id: bill[:id],
                                            amount: left, method:, paid_on: today.iso8601, recorded_by: owner)
        end

        # Core takes an answer up to the last real day, so the quote is open again for a moment.
        def answer(bill)
          last_day = ::Invoices.find!(@db, merchant_id:, id: bill[:id])[:due_on]
          move(bill[:id], Date.today + 1)
          yield.tap { move(bill[:id], last_day) }
        end

        def move(id, due_on) = @db[::Invoices::TABLE].where(id:).update(due_on:)

        # The steps that follow are about the invoice it became.
        def accept(bill, name, day)
          made = answer(bill) { ::Invoices::Customer.accept(@db, code: bill[:code], name:) }
          bill[:id] = made[:id]
          bill[:code] = made[:code]
          date(made[:id], today + bill[:plan][:due_days])
          remind_later(made[:id], day, bill[:plan][:due_days])
        end

        def remind_later(id, day, due)
          ::Invoices::Reminders::DAYS.each do |offset|
            @builder.later(day + due + offset, REMIND_HOUR, SHOP) { remind(id) } if (due + offset).positive?
          end
        end

        # Core sends those whose time has come, and leaves a paid one alone.
        def remind(id)
          Jwallet::Shared::Db.transaction(@db) do
            row = @db[::Invoices::TABLE].where(id:, paid_at: nil, cancelled_at: nil)
            row.update(next_reminder_at: Sequel::CURRENT_TIMESTAMP)
          end
          ::Invoices::Reminders.run(@db)
        end

        def invoice(id) = ::Invoices.find!(@db, merchant_id:, id:)
        def today = Timeline.moment.getutc.to_date
        def ids = @actions.world.shop(Catalog.shop(SHOP))
        def merchant_id = ids.fetch("merchant_id")
        def owner = ids.fetch("owner_id")
      end
    end
  end
end
