# frozen_string_literal: true

module Jwallet
  module Demo
    # What the shop with a till says about each thing it sells, beyond its name
    # and price: a heading, a line of text, options, and how many it keeps.
    module Shelf
      PHOTOS = File.expand_path("../../../photos", __dir__)
      Item = Data.define(:category, :description, :options, :keeps)

      choice = ->(name, price = 0, **more) { { name:, price:, **more } }
      size = { name: "Size", kind: "ONE", choices: [choice.call("Small"), choice.call("Large", 80)] }
      milk = { name: "Milk", kind: "ONE",
               choices: [choice.call("Whole"), choice.call("Oat", 60), choice.call("Almond", 60),
                         choice.call("Soy", 50, available: false)] }
      extras = { name: "Extras", kind: "ANY",
                 choices: [choice.call("Extra shot", 90), choice.call("Vanilla", 50), choice.call("Decaf")] }
      oat = { **milk, choices: [choice.call("Oat"), choice.call("Whole"), choice.call("Almond")] }
      leaf = { name: "Tea", kind: "ONE",
               choices: [choice.call("Breakfast"), choice.call("Earl Grey"), choice.call("Fresh mint")] }
      grind = { name: "Grind", kind: "ONE", choices: [choice.call("Whole bean"), choice.call("Espresso"), choice.call("Filter")] }
      glaze = { name: "Colour", kind: "ONE", choices: [choice.call("Oat white"), choice.call("Moss"), choice.call("Ink")] }
      warm = { name: "How", kind: "ONE", choices: [choice.call("As it is"), choice.call("Warmed")] }

      ITEMS = {
        "Espresso" => ["Coffee", "Our Ember blend, short and syrupy.", [extras]],
        "Oat flat white" => ["Coffee", "Two shots under silky oat milk.", [size, oat, extras]],
        "Filter of the day" => ["Coffee", "Brewed by the hour. Ask us what is on.", [size]],
        "Iced latte" => ["Coffee", "Cold milk, two shots, plenty of ice.", [size, milk, extras]],
        "Hot chocolate" => ["Not coffee", "Dark chocolate, melted, not powdered.", [size, milk]],
        "Pot of tea" => ["Not coffee", "Loose leaf, enough for two cups.", [leaf]],
        "Almond croissant" => ["Bakes", "Twice baked, with a frangipane middle.", [warm], 14],
        "Cardamom bun" => ["Bakes", "Knotted by hand and out of the oven at seven.", [warm], 18],
        "Banana bread" => ["Bakes", "A thick slice, with walnuts.", [warm], 5],
        "Cheese toastie" => ["Lunch", "Three cheeses and mustard on sourdough.", []],
        "Ember espresso, 500 g" => ["To take home", "Chocolate, cherry and brown sugar. Roasted on Mondays.", [grind], 24],
        "Ceramic keep cup" => ["To take home", "Thrown and glazed two streets away. Holds a large.", [glaze], 11]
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
