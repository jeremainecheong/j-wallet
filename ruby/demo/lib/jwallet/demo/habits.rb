# frozen_string_literal: true

module Jwallet
  module Demo
    # Who is around at the visitor's shop on a day, so that its customer list
    # has more than regulars on it: some stop coming, some of those return once
    # the shop has written to them, and some only look in now and then. Always
    # the same for the same person.
    module Habits
      SHOP = "fern-and-field"
      # Days of a 180-day story, like Catalog's. Away long enough to have lapsed.
      LEFT = 86..128
      # Away since then, and back again after the message on day 150 or the one sent by itself.
      RETURNED = { 80..100 => 151..160, 108..113 => 159..168 }.freeze
      VISITING = 40
      VISIT_LASTS = 4
      # Came once, some weeks after joining. Some are back this many days later.
      TRIED = 1..70
      LIKED_IT = 6..20
      TRYING_LASTS = 9

      module_function

      def around(crowd, shop, day) = shop.slug == SHOP ? crowd.select { |buyer| around?(buyer, day) } : crowd

      def around?(buyer, day)
        rng = Random.new(buyer.slug.sum * 17)
        case rng.rand
        when ...0.24 then buyer.joins > 60 || day < rng.rand(LEFT)
        when ...0.46
          left, back = RETURNED.to_a.sample(random: rng)
          buyer.joins > 60 || !(rng.rand(left)...rng.rand(back)).cover?(day)
        when ...0.52 then (day + rng.rand(VISITING)) % VISITING < VISIT_LASTS
        when ...0.86 then tried?(buyer, day, rng)
        else true
        end
      end

      def tried?(buyer, day, rng)
        first = buyer.joins + rng.rand(TRIED)
        day.between?(first, first + TRYING_LASTS) || (rng.rand < 0.35 && day > first + TRYING_LASTS + rng.rand(LIKED_IT))
      end
    end
  end
end
