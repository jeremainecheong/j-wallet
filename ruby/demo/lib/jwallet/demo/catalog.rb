# frozen_string_literal: true

module Jwallet
  module Demo
    # The cast of the demo world. Every shop, product and person here is made
    # up, and every address uses the reserved .example domain.
    module Catalog
      # rate:   purchases on an ordinary day once the shop is well known
      # opens:  the day of the story on which the shop joins
      # hours:  when its customers buy (see HOURS)
      Shop = Data.define(:slug, :name, :legal_name, :owner, :fee_bps, :rate, :opens, :hours, :products, :traits) do
        def domain = "#{slug}.example"
        def email = "hello@#{domain}"
        def trait?(name) = traits.include?(name)
      end

      Buyer = Data.define(:slug, :first_name, :last_name, :country, :tier, :joins, :habit, :cards, :favourites) do
        def name = "#{first_name} #{last_name}".strip
        def guest? = slug == "guest"
        def email = "#{slug}@post.example"
        def verified? = tier == "VERIFIED"
        def can_send? = tier != "UNVERIFIED"
      end

      HOURS = {
        "morning" => [[6, 2], [7, 7], [8, 10], [9, 9], [10, 6], [11, 5], [12, 5], [13, 4], [14, 3], [15, 4], [16, 3], [17, 2]],
        "day" => [[8, 1], [9, 3], [10, 5], [11, 6], [12, 8], [13, 7], [14, 6], [15, 6], [16, 6], [17, 7], [18, 6], [19, 4]],
        "evening" => [[9, 1], [11, 3], [12, 5], [14, 3], [16, 4], [17, 5], [18, 7], [19, 9], [20, 10], [21, 8], [22, 4], [23, 1]]
      }.freeze

      SHOPS = [
        Shop.new(
          slug: "fern-and-field", name: "Fern & Field", legal_name: "Fern and Field Goods LLC",
          owner: %w[Rowan Ashdown], fee_bps: 250, rate: 6.0, opens: 0, hours: "morning", traits: %w[subscribes webhooks],
          products: [["Olive oil, 750 ml", 1950], ["Candle refill, pair", 1425], ["Soap and a greeting card", 925],
                     ["Honey, six jars", 2400], ["Window box kit", 5800], ["Flowers, large bunch", 1650],
                     ["Olive oil soap", 525], ["Stoneware vase", 2850], ["Wreath class for two", 12_000],
                     ["Linen napkins, set of four", 1875], ["Country loaf and honey", 875], ["Office plants, set of three", 9450]]
        ),
        Shop.new(
          slug: "northside-books", name: "Northside Books", legal_name: "Northside Books Cooperative",
          owner: %w[Imogen Farrow], fee_bps: 275, rate: 2.8, opens: 0, hours: "evening", traits: %w[webhooks],
          products: [["The Salt Cartographer, hardback", 2699], ["A Year of Small Boats", 1599],
                     ["Notes for a Night Garden", 1850],
                     ["Children's picture book bundle", 3200], ["Gift card", 5000], ["Three for two paperbacks", 3198],
                     ["Signed first edition, Low Winter Sun", 6400], ["Book club, monthly", 2200]]
        ),
        Shop.new(
          slug: "marrow-street-bakery", name: "Marrow Street Bakery", legal_name: "Marrow Street Bakery LLC",
          owner: %w[Teodor Vance], fee_bps: 250, rate: 3.2, opens: 0, hours: "morning", traits: [],
          products: [["Country loaf and butter", 1150], ["Pastry box for six", 2700], ["Celebration cake", 6800],
                     ["Sourdough, sliced", 850], ["Cardamom buns, four", 1400], ["Lunch for two", 2350]]
        ),
        Shop.new(
          slug: "tallow-and-wick", name: "Tallow & Wick Candles", legal_name: "Tallow and Wick Candle Works",
          owner: %w[Odile Merrin], fee_bps: 290, rate: 1.4, opens: 0, hours: "evening", traits: [],
          products: [["Cedar and smoke candle", 3400], ["Beeswax tapers, set of eight", 2600], ["Discovery set", 4200],
                     ["Fig leaf diffuser", 4800], ["Refill, two pounds", 3100]]
        ),
        Shop.new(
          slug: "kestrel-cycles", name: "Kestrel Cycles", legal_name: "Kestrel Cycle Workshop LLC",
          owner: %w[Bram Hollis], fee_bps: 220, rate: 0.5, opens: 9, hours: "day", traits: %w[captures_later],
          products: [["Full service", 14_500], ["Commuter wheelset", 32_900], ["Brake overhaul", 7800],
                     ["Gravel tyres, pair", 11_200], ["Kestrel Two city bike", 89_000], ["Bike fitting", 9500]]
        ),
        Shop.new(
          slug: "pearl-and-pine", name: "Pearl & Pine Tea", legal_name: "Pearl and Pine Tea LLC",
          owner: %w[Saskia Doyle], fee_bps: 275, rate: 3.4, opens: 16, hours: "day", traits: [],
          products: [["Brown sugar milk tea", 650], ["Jasmine green, lychee pearls", 600], ["Taro latte", 675],
                     ["Two milk teas and a mochi", 1675], ["Iced oolong, large", 550], ["Tea for the office, eight cups", 4800]]
        ),
        Shop.new(
          slug: "ash-and-comb", name: "Ash & Comb Barbers", legal_name: "Ash and Comb Barbers LLC",
          owner: %w[Linus Okafor-Reed], fee_bps: 290, rate: 1.4, opens: 24, hours: "day", traits: [],
          products: [["Haircut", 3200], ["Haircut and beard", 5600], ["Beard trim", 1850],
                     ["Hot towel shave", 3400], ["Matte clay, 100 ml", 2200]]
        ),
        Shop.new(
          slug: "plum-harbor", name: "Plum Harbor Ceramics", legal_name: "Plum Harbor Ceramics Studio",
          owner: %w[Noor Castellan], fee_bps: 290, rate: 1.1, opens: 33, hours: "evening", traits: [],
          products: [["Stoneware mug, pair", 5200], ["Serving bowl, ash glaze", 8600], ["Dinner set for four", 24_800],
                     ["Wheel throwing class", 7500], ["Bud vase", 3300]]
        ),
        Shop.new(
          slug: "juniper-and-rust", name: "Juniper & Rust Plants", legal_name: "Juniper and Rust Nursery LLC",
          owner: %w[Calla Wrenfield], fee_bps: 275, rate: 1.4, opens: 45, hours: "day", traits: [],
          products: [["Olive tree, 1.2 m", 9800], ["Terracotta planter, large", 4600], ["Fern trio", 3900],
                     ["Repotting service", 2500], ["Monthly plant box", 3400]]
        ),
        Shop.new(
          slug: "lantern-lane", name: "Lantern Lane Toys", legal_name: "Lantern Lane Toy Company",
          owner: %w[Hugo Penhallow], fee_bps: 275, rate: 1.3, opens: 58, hours: "day", traits: %w[reserve],
          products: [["Wooden train set", 6800], ["Puzzle, 500 pieces", 2400], ["Night light, moon", 3200],
                     ["Build a kite kit", 1950], ["Plush fox", 2750]]
        ),
        Shop.new(
          slug: "saltgrass", name: "Saltgrass Outfitters", legal_name: "Saltgrass Outfitters Inc",
          owner: %w[Marlowe Finch], fee_bps: 260, rate: 1.2, opens: 71, hours: "evening", traits: %w[risk_hold],
          products: [["Wax jacket", 21_500], ["Merino socks, three pairs", 4200], ["Two person tent", 32_400],
                     ["Enamel camp set", 5400], ["Canvas day pack", 11_800]]
        ),
        Shop.new(
          slug: "velvet-anchor", name: "Velvet Anchor Records", legal_name: "Velvet Anchor Records LLC",
          owner: %w[Dara Quillon], fee_bps: 290, rate: 1.3, opens: 86, hours: "evening", traits: [],
          products: [["Tidewater Blues, LP", 3200], ["Midnight Ferry, coloured vinyl", 3800], ["Turntable belt and stylus", 6400],
                     ["Crate of five, staff picks", 8900], ["In-store session ticket", 2500]]
        ),
        Shop.new(
          slug: "oddment-vintage", name: "Oddment Vintage", legal_name: "Oddment Vintage Traders",
          owner: %w[Perrin Lacey], fee_bps: 320, rate: 1.0, opens: 104, hours: "evening", traits: %w[reserve payout_fails],
          products: [["Wool overcoat, 1960s", 14_800], ["Brass desk lamp", 8200], ["Silk scarf", 3600],
                     ["Enamel sign", 11_500], ["Leather satchel", 9600]]
        ),
        Shop.new(
          slug: "moonpetal", name: "Moonpetal Skincare", legal_name: "Moonpetal Skincare LLC",
          owner: %w[Yara Linden], fee_bps: 290, rate: 0.0, opens: 178, hours: "day", traits: %w[onboarding], products: []
        )
      ].freeze

      # Shops that give their regulars something back, and the day they started.
      REWARDS = {
        "fern-and-field" => [14, { kind: "STAMPS", every: 8, reward_amount: 800, min_purchase: 500, expiry_months: 6 }],
        "northside-books" => [21, { kind: "CASHBACK", percent_bps: 500, min_purchase: 0, expiry_months: 12 }],
        "marrow-street-bakery" => [30, { kind: "CASHBACK", percent_bps: 300, min_purchase: 0, expiry_months: 6 }],
        "pearl-and-pine" => [18, { kind: "STAMPS", every: 8, reward_amount: 700, min_purchase: 500, expiry_months: 6 }],
        "ash-and-comb" => [34, { kind: "STAMPS", every: 6, reward_amount: 3200, min_purchase: 1800, expiry_months: 12 }],
        "plum-harbor" => [40, { kind: "STAMPS", every: 6, reward_amount: 2500, min_purchase: 3000, expiry_months: 12 }]
      }.freeze

      # Discount codes: the day a shop starts one, its terms, and the day it stops it (nil: still working).
      # The first one an order qualifies for is the one people try.
      CODES = {
        "fern-and-field" => [
          [120, { code: "SLOWTUESDAY", kind: "PERCENT", percent_bps: 2000 }, 150],
          [151, { code: "TAKE5", kind: "AMOUNT", amount: 500, min_spend: 2500, max_uses: 200 }, nil],
          [40, { code: "HELLO10", kind: "PERCENT", percent_bps: 1000, once_per_customer: true }, nil]
        ],
        "northside-books" => [[90, { code: "READMORE", kind: "PERCENT", percent_bps: 1500, min_spend: 4000 }, nil]]
      }.freeze
      CODE_CHANCE = 0.12

      # Sales tax, in parts per million, which shops add at the till and include everywhere else. Groceries
      # are not taxed.
      TAX = {
        "fern-and-field" => { name: "Sales tax", percent_ppm: 88_750, number: "NY 47-2093318" },
        "northside-books" => { name: "Sales tax", percent_ppm: 62_500, number: "MA 11830274" },
        "marrow-street-bakery" => { name: "Meals tax", percent_ppm: 70_000, number: "" }
      }.freeze
      UNTAXED = ["Olive oil, 750 ml", "Country loaf", "Wildflower honey"].freeze

      # Things sold at an address of their own (payment links).
      # amount:   the price, or nil when the buyer chooses, usually near suggested
      # quantity: how many there are, or nil for no limit
      # rate:     sales on an ordinary day; opens as for shops
      Link = Data.define(:slug, :shop, :title, :description, :amount, :suggested, :quantity, :rate, :opens)
      LINKS = [
        Link.new(slug: "tree-fund", shop: "fern-and-field", title: "Plant a tree on Mill Street", amount: nil,
                 suggested: 500, quantity: nil, description: "Every cent goes to the street tree fund.", rate: 1.3, opens: 60),
        Link.new(slug: "wreath-class", shop: "fern-and-field", title: "Wreath class, Saturday 10 am", amount: 6500,
                 suggested: nil, quantity: 12, description: "Two hours with Iris. Flowers, wire and scissors included.",
                 rate: 0.9, opens: 167),
        Link.new(slug: "harvest-box", shop: "fern-and-field", title: "Harvest box, first pick", amount: 4800, suggested: nil,
                 quantity: 15, description: "Fruit, honey and flowers from three farms nearby.", rate: 1.6, opens: 128),
        Link.new(slug: "market-stall", shop: "fern-and-field", title: "Market stall: flowers", amount: 650, suggested: nil,
                 quantity: nil, description: "Scan, pay, take a bunch from the bucket.", rate: 1.8, opens: 140),
        Link.new(slug: "signed-edition", shop: "northside-books", title: "Low Winter Sun, signed", amount: 6400, suggested: nil,
                 quantity: 30, description: "Signed and numbered at the shop. One each, please.", rate: 0.7, opens: 135),
        Link.new(slug: "loaf-forward", shop: "marrow-street-bakery", title: "Buy a loaf for a neighbour", amount: nil,
                 suggested: 850, quantity: nil, description: "We bake it and hand it to someone who needs it.", rate: 0.6,
                 opens: 90),
        Link.new(slug: "session-night", shop: "velvet-anchor", title: "In-store session, Friday 8 pm", amount: 2500,
                 suggested: nil, quantity: 40, description: "Forty seats among the records. Doors at half past seven.",
                 rate: 1.1, opens: 150)
      ].freeze

      # Someone who pays a link by card without an account.
      GUEST = Buyer.new(slug: "guest", first_name: "Someone", last_name: "", country: "US", tier: "GUEST", joins: 0,
                        habit: "card", cards: %w[pm_card_visa], favourites: [])

      # The two people the demo is told through: the visitor signs in as Ines.
      INES = Buyer.new(slug: "ines.calder", first_name: "Ines", last_name: "Calder", country: "US", tier: "VERIFIED", joins: 4,
                       habit: "wallet", cards: %w[pm_card_visa pm_card_amex],
                       favourites: %w[fern-and-field ash-and-comb northside-books plum-harbor])
      MAYA = Buyer.new(slug: "maya.brandt", first_name: "Maya", last_name: "Brandt", country: "US", tier: "VERIFIED", joins: 2,
                       habit: "wallet", cards: %w[pm_card_mastercard], favourites: %w[tallow-and-wick marrow-street-bakery])

      # Spent a bank top-up that then came back, and owes the difference.
      WREN = Buyer.new(slug: "wren.hallam", first_name: "Wren", last_name: "Hallam", country: "US", tier: "VERIFIED", joins: 40,
                       habit: "wallet", cards: %w[pm_card_visa_debit], favourites: %w[northside-books])

      NAMES = %w[
        Theo/Lindqvist Priya/Raman Callum/Osei Hana/Whitlock Mateo/Reyes Freya/Holm Idris/Bakare Lena/Marchetti
        Oscar/Nolan Amara/Fenwick Jonah/Sable Mei/Harrow Rafael/Duarte Elsie/Dunmore Kofi/Mensah-Clarke Nina/Voss
        Silas/Redfern Tamsin/Okoro Leo/Castellan Ada/Winslow Yusuf/Demir Clara/Halloway Dev/Ashwin Ingrid/Pell
        Marcus/Loxley Zadie/Quinn Felix/Arbour Rosa/Tidwell Arjun/Blackwood Maeve/Sorrel Hugo/Lantz Selma/Karlsen
        Omar/Farouk Juno/Pemberton Caleb/Stroud Anika/Rosen Wes/Garrick Paloma/Ibarra Ravi/Oakes Greta/Moss
        Emil/Farthing Lucia/Brandao Tobias/Crane Noemi/Alder Isaac/Ferrow Thalia/Marsh Bruno/Hartsfield Simone/Ivory
        Kai/Underhill Delphine/Roux Aaron/Pike Beatriz/Nunes Cormac/Daly Dina/Haddad Ewan/Rigby Fatima/Zahran
        Gabe/Lindell Harriet/Stone Ian/Mowbray Jia/Lam Kieran/Boyle Laila/Mansour Malik/Trent Nadine/Coster
        Owen/Tarrant Petra/Novotny Quentin/Hale Ruth/Abelson Sanjay/Mistry Tess/Corrigan Umar/Siddall Vera/Kowal
        Will/Prentice Xenia/Markou Yara/Benali Zack/Morrow Alma/Torres Bennett/Sharpe Chidi/Eze Daphne/Lowell
        Elliot/Vance Farah/Imran Gus/Whitaker Holly/Tran Imran/Sadiq Jess/Kilbride Kenji/Mori Lottie/Barnes
        Milo/Ferrante Nora/Eklund Otis/Greer Phoebe/Lang Reza/Karimi Sadie/Mullen Tariq/Osman Una/Brennan
        Victor/Salas Willa/Frost Yuki/Tanabe Zoe/Petrakis Andre/Colbert Bridget/Shaw Cyrus/Nazari Della/Whitcomb
        Eamon/Reilly Flora/Neville Graham/Tully Hye-jin/Seo
      ].freeze
      CARDS = %w[pm_card_visa pm_card_mastercard pm_card_visa_debit pm_card_amex].freeze
      COUNTRIES = %w[US US US GB CA SG].freeze
      HABITS = %w[wallet card card mixed].freeze

      module_function

      def shop(slug) = SHOPS.find { |s| s.slug == slug } || raise(KeyError, "no shop #{slug}")

      # What the till adds to a basket of [[name, price], ...].
      def counter_tax(basket)
        taxed = basket.sum { |name, price| UNTAXED.include?(name) ? 0 : price }
        ((taxed * TAX.fetch(TILL.shop)[:percent_ppm]) + 500_000) / 1_000_000
      end

      # What someone pays at a link: its price, or an amount near the suggested one.
      def price(link, rng) = link.amount || [300, link.suggested, link.suggested, 1000, 1500].sample(random: rng)

      # Everyone, the same people every time: who joins when, how they
      # like to pay and where they shop follow from their place in the list.
      def buyers
        @buyers ||= [MAYA, INES] + NAMES.each_with_index.map do |name, i|
          first, last = name.split("/")
          rng = Random.new(7919 * (i + 1))
          Buyer.new(slug: "#{first}.#{last}".downcase, first_name: first, last_name: last, country: COUNTRIES.sample(random: rng),
                    tier: tier(i), joins: i < 12 ? i / 4 : 5 + ((i - 12) * 165 / NAMES.size) + rng.rand(6),
                    habit: HABITS.sample(random: rng), cards: CARDS.sample(rng.rand(1..2), random: rng),
                    favourites: SHOPS.reject { |s| s.trait?("onboarding") }.map(&:slug).sample(3, random: rng))
        end + [WREN]
      end

      # Who buys things of their own accord; Ines and Wren have their own stories.
      def crowd = buyers - [INES, WREN]

      def tier(index)
        case index % 10
        when 3, 7 then "BASIC"
        when 9 then "UNVERIFIED"
        else "VERIFIED"
        end
      end
    end
  end
end
