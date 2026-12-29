# frozen_string_literal: true

module Jwallet
  module Demo
    # Gift cards: which shops sell them, and who gives one to whom. Most are
    # saved to a wallet the next day and spent there on later visits, ahead of
    # anything else. Ines has one from a friend when the visitor arrives.
    class Gifting
      # The day each shop starts.
      SHOPS = { "fern-and-field" => 45, "northside-books" => 60 }.freeze
      # Days before the end, shop, amount and what is written on it.
      GIFTS = [
        [112, "fern-and-field", 25_00, "Happy birthday! Pick something you love."],
        [97, "northside-books", 50_00, "For the train rides."],
        [83, "fern-and-field", 50_00, "Thank you for looking after the cat."],
        [71, "fern-and-field", 25_00, "Good luck on Monday."],
        [58, "northside-books", 40_00, "Something long for the holidays."],
        [47, "fern-and-field", 100_00, "For the new kitchen."],
        [36, "northside-books", 25_00, "I still owe you a paperback."],
        [28, "fern-and-field", 30_00, "Welcome to the neighbourhood!"],
        [19, "fern-and-field", 50_00, "You earned this one."],
        [12, "northside-books", 75_00, "From all of us on the third floor."],
        [7, "fern-and-field", 25_00, "Get well soon."],
        [5, "fern-and-field", 50_00, "Happy holidays!"]
      ].freeze
      FOR_INES = [2, "northside-books", 40_00, "For the shelf you just built."].freeze
      # Nobody has saved these yet, so whoever has the link can still spend them.
      WAITING = 2

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
      end

      # Puts what happens on a day on the builder's agenda.
      def plan(day)
        gift = GIFTS.index { |left, *| @script.days - day == left }
        give(day, gift, *GIFTS[gift].drop(1), to: people(gift).last) if gift
        left, *ines = FOR_INES
        give(day, GIFTS.size, *ines, to: Catalog::INES) if @script.days - day == left
      end

      # A shop that opened on a day starts selling them later on.
      def open(front, shop, day)
        starts = SHOPS[shop.slug] or return
        @builder.later([starts * @script.days / 180, day + 1].max, 7, shop.slug) { front.sell_gift_cards(shop) }
      end

      private

      def give(day, number, slug, amount, message, to:)
        from = people(number).first
        @builder.later(day, 12, from.slug) do
          next unless [from, to].all? { @actions.world.buyers.key?(it.slug) }

          code = @actions.buy_gift_card(Catalog.shop(slug), from, to, amount, message) or next
          next if number.between?(GIFTS.size - WAITING, GIFTS.size - 1)

          @builder.later(day + 1, 7, to.slug) { @actions.save_gift_card(to, code) }
        end
      end

      # Two people who were here from early on.
      def people(number)
        early = Catalog.crowd.sort_by(&:joins)
        [early[number % 12], early[12 + (number % 12)]]
      end
    end
  end
end
