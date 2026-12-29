# frozen_string_literal: true

module Jwallet
  module Demo
    # What the shop with a till says about each thing it sells, beyond its name
    # and price: a heading, a line of text, options, and how many it keeps.
    module Shelf
      PHOTOS = File.expand_path("../../../photos", __dir__)
      Item = Data.define(:category, :description, :options, :keeps)

      choice = ->(name, price = 0, **more) { { name:, price:, **more } }
      scent = { name: "Scent", kind: "ONE",
                choices: [choice.call("Lavender"), choice.call("Cedar"), choice.call("Unscented"),
                          choice.call("Rose", 50, available: false)] }
      herb = { name: "Herb", kind: "ONE", choices: [choice.call("Basil"), choice.call("Mint"), choice.call("Thyme")] }
      size = { name: "Size", kind: "ONE", choices: [choice.call("Small"), choice.call("Large", 400)] }
      gift = { name: "Extras", kind: "ANY", choices: [choice.call("Gift wrap", 200), choice.call("Handwritten note", 50)] }
      inside = { name: "Inside", kind: "ONE",
                 choices: [choice.call("Blank"), choice.call("Happy birthday"), choice.call("Thank you")] }
      colour = { name: "Colour", kind: "ONE", choices: [choice.call("Natural"), choice.call("Green"), choice.call("Red")] }
      slice = { name: "How", kind: "ONE", choices: [choice.call("Whole"), choice.call("Sliced")] }
      taste = { name: "Taste", kind: "ONE", choices: [choice.call("Mild"), choice.call("Peppery")] }
      glaze = { name: "Colour", kind: "ONE", choices: [choice.call("Oat white"), choice.call("Moss"), choice.call("Ink")] }

      ITEMS = {
        "Poppy seeds" => ["Garden", "Red field poppies. Sow in spring, or in autumn if you are patient.", []],
        "Herb pot" => ["Garden", "Grown on our own roof. Likes a sunny sill.", [herb, gift]],
        "Garden twine" => ["Garden", "Eighty metres of jute that ties up anything.", [colour]],
        "Olive oil soap" => ["Home", "Cut by hand and dried for six weeks.", [scent, gift]],
        "Beeswax candle" => ["Home", "Burns for thirty hours and smells of honey.", [size, gift]],
        "Long matches" => ["Home", "For candles in deep jars.", [], 5],
        "Linen tea towel" => ["Home", "Washed soft. Gets better every year.", []],
        "Stoneware vase" => ["Home", "Thrown and glazed two streets away.", [glaze, gift], 11],
        "Greeting card" => ["Paper", "Printed on a press older than the shop.", [inside]],
        "Country loaf" => ["Pantry", "From the bakery on Marrow Street, every morning.", [slice], 14],
        "Wildflower honey" => ["Pantry", "From the hives behind Canal Row.", [], 18],
        "Olive oil, 750 ml" => ["Pantry", "Pressed in November by a family of four.", [taste], 24]
      }.transform_values { |category, description, options, keeps| Item.new(category:, description:, options:, keeps:) }.freeze

      module_function

      # What Catalog.save takes besides a name and a price.
      def fields(name) = ITEMS.fetch(name).to_h.slice(:category, :description, :options)

      # What a sale takes for [[name, price], ...], each as most people have it.
      def lines(db, merchant_id, basket)
        on_sale = ::Catalog.on_sale(db, merchant_id).to_h { |item| [item[:name], item] }
        basket.tally.map do |(name, _), quantity|
          { item_id: on_sale.fetch(name)[:id], choices: usual(on_sale[name]), quantity: }
        end
      end

      # Puts the picture of something in the shop's files and returns its id, or nil without one.
      def photo(db, merchant_id, name)
        file = File.join(PHOTOS, "#{name.downcase.gsub(/[^a-z0-9]+/, '-').delete_suffix('-')}.webp")
        return unless File.exist?(file)

        # In a transaction of its own, which gives it a date in the story.
        Jwallet::Shared::Db.transaction(db) { ::Catalog::Photos.add(it, merchant_id:, bytes: File.binread(file)) }
      end

      # The first of each option, which costs nothing extra: what most people order.
      def usual(product) = product[:options].select { it["kind"] == "ONE" }.map { it["choices"].first["id"] }
    end
  end
end
