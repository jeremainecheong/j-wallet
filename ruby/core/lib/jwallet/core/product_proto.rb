# frozen_string_literal: true

module Jwallet
  module Core
    # A product between the catalog pack and its message.
    module ProductProto
      V1 = Jwallet::Core::V1
      Kind = V1::ItemOption::Kind

      module_function

      def build(row)
        V1::TillItem.new(id: row[:id], name: row[:name], archived: !row[:archived_at].nil?, online: row[:online],
                         price: V1::Money.new(amount_minor: row[:price], currency: row[:currency]),
                         description: row[:description], category: row[:category], options: row[:options].map { option(it) },
                         stock: row[:stock], photo_id: row[:photo_id].to_s,
                         tax_rate_id: row[:untaxed] ? ::Tax::UNTAXED : row[:tax_rate_id].to_s)
      end

      # The fields a SaveTillItemRequest carries, for Catalog.save.
      def given(request)
        present = %i[description category online photo_id tax_rate_id].select { request.public_send(:"has_#{it}?") }
        fields = present.to_h { [it, request.public_send(it)] }
        fields[:options] = request.options.options.map { typed(it) } if request.options
        fields
      end

      def option(group)
        choices = group["choices"].map do |choice|
          V1::ItemChoice.new(id: choice["id"], name: choice["name"], price_minor: choice["price"], sold_out: !choice["available"])
        end
        V1::ItemOption.new(id: group["id"], name: group["name"], kind: Kind.const_get("KIND_#{group['kind']}"), choices:)
      end

      def typed(option)
        choices = option.choices.map { { id: it.id, name: it.name, price: it.price_minor, available: !it.sold_out } }
        { id: option.id, name: option.name, kind: option.kind.to_s.delete_prefix("KIND_"), choices: }
      end
      private_class_method :option, :typed
    end
  end
end
