# frozen_string_literal: true

module Jwallet
  module Demo
    # The people who top up from a bank account. Ines links one that turns out
    # to be empty, then her real one, and lets it keep her wallet topped up;
    # her latest top-up is still on its way when the visitor arrives. Wren
    # spends a first top-up before the bank sends it back, and owes the money.
    class BankMoney
      EMPTY = "pm_usBankAccount_insufficientFunds"
      GOOD = "pm_usBankAccount_success"
      CLOSED = "pm_usBankAccount_accountClosed"
      # When the balance drops below 200, add 200, up to 1,000 in 30 days.
      RULE = { threshold: 200_00, amount: 200_00, monthly_cap: 1_000_00 }.freeze
      ANSWER_HOUR = 14 # UTC; the Stripe fake hears from banks on the hour

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
      end

      # Puts what happens on a day on the builder's agenda.
      def plan(day)
        case @script.days - day
        when 118 then ines(day, 9) { first_try(day) }
        when 64 then ines(day, 10) { link_and_top_up }
        when 50 then ines(day, 10) { @actions.top_up_automatically(Catalog::INES, @account, **RULE) }
        when 1 then (ines(day, 9) { send_from_bank(Catalog::INES, @account, 150_00) } if @account)
        when 11 then wren(day, 9) { overspend }
        end
        ines(day, 21) { @actions.run_automatic_top_ups.each { |payment| follow(Catalog::INES, payment) } } if @account
      end

      private

      def ines(day, hour, &) = @builder.later(day, hour, Catalog::INES.slug, &)
      def wren(day, hour, &) = @builder.later(day, hour, Catalog::WREN.slug, &)

      def first_try(day)
        empty = @actions.link_bank(Catalog::INES, EMPTY)
        send_from_bank(Catalog::INES, empty, 80_00)
        ines(day + 9, 18) { @actions.unlink_bank(Catalog::INES, empty) }
      end

      def link_and_top_up
        @account = @actions.link_bank(Catalog::INES, GOOD)
        send_from_bank(Catalog::INES, @account, 200_00)
      end

      # The first 100 of a bank top-up can be spent at once.
      def overspend
        wren = Catalog::WREN
        send_from_bank(wren, @actions.link_bank(wren, CLOSED), 120_00)
        shop = Catalog.shop("northside-books")
        item, amount = shop.products.max_by(&:last)
        amount = [amount, @actions.balance(wren)].min
        Timeline.pass(1800)
        @actions.pay(shop, wren, item, @actions.order(shop, item, amount), amount, from_wallet: amount)
      end

      def send_from_bank(buyer, account, amount) = follow(buyer, @actions.bank_top_up(buyer, account, amount))

      def follow(buyer, payment)
        due = BankTopups::Calendar.arrival(Timeline.moment)
        answer = Time.utc(due.year, due.month, due.day, ANSWER_HOUR, 5)
        @builder.on(answer, buyer.slug) { @actions.hear_from_bank(payment) }
      end
    end
  end
end
