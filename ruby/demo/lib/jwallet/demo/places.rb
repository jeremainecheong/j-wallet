# frozen_string_literal: true

module Jwallet
  module Demo
    # Where Fern & Field sells over the counter.
    # rate:    sales on an ordinary day; opens as for shops
    # staff:   who sells there, each with a PIN of their own
    # device:  the first name of the team member who is signed in on its tills
    # manager: joins the team for this place alone
    Place = Data.define(:name, :address, :opens, :rate, :tills, :staff, :device, :manager)

    PLACES = [
      Place.new(name: "Mill Street", address: "14 Mill Street, Brooklyn, NY", opens: 118, rate: 12.0,
                tills: ["Front counter", "Garden window"], device: "wren", manager: nil,
                staff: ["Wren Abbott", "Iris Vantongeren", "Jun Okabe", "Tilda Crewe"]),
      Place.new(name: "Canal Row", address: "3 Canal Row, Brooklyn, NY", opens: 146, rate: 9.0,
                tills: ["Counter"], device: "hollis", manager: "Hollis Vane",
                staff: ["Odette Crane", "Hollis Vane", "Pax Ellery"])
    ].freeze

    module Catalog
      # What Fern & Field sells over its counters, at tills that opened in the last months of the story.
      Till = Data.define(:shop, :places, :items) do
        def opens = places.map(&:opens).min
      end
      TILL = Till.new(shop: "fern-and-field", places: PLACES,
                      items: [["Poppy seeds", 325], ["Olive oil soap", 525], ["Greeting card", 400], ["Beeswax candle", 575],
                              ["Herb pot", 475], ["Garden twine", 375], ["Country loaf", 450], ["Wildflower honey", 425],
                              ["Long matches", 395], ["Linen tea towel", 850], ["Olive oil, 750 ml", 1950],
                              ["Stoneware vase", 2850]])
    end
  end
end
