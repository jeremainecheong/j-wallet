# frozen_string_literal: true

# What the till screen reads. Amounts are in minor units, times in unix seconds.
module TillPresenter
  module_function

  def till(till)
    { "object" => "till", "merchant_name" => till.merchant_name, "currency" => till.currency.downcase, "tips" => till.tips,
      "items" => till.items.map { item(it) }, "registers" => till.registers.map { register(it) },
      "register" => till.register_id.presence, "staff" => till.staff.map { person(it) },
      "person" => till.person && person(till.person), "clock" => till.clock,
      "tax" => till.tax && TaxPresenter.settings(till.tax) }
  end

  def register(register)
    { "id" => register.id, "object" => "till_register", "name" => register.name, "location" => register.location_id.presence,
      "location_name" => register.location_name.presence }
  end

  def person(person) = { "id" => person.id, "name" => person.name, "working_since" => person.working_since&.seconds }

  def item(item)
    { "id" => item.id, "object" => "till_item", "name" => item.name, "price" => item.price.amount_minor,
      "archived" => item.archived, "description" => item.description, "category" => item.category,
      "options" => item.options.map { option(it) }, "stock" => (item.stock if item.has_stock?), "online" => item.online,
      "photo" => item.photo_id.presence, "tax_rate" => item.tax_rate_id.presence }
  end

  def option(option)
    choices = option.choices.map do |choice|
      { "id" => choice.id, "name" => choice.name, "price" => choice.price_minor, "sold_out" => choice.sold_out }
    end
    { "id" => option.id, "name" => option.name, "kind" => option.kind == :KIND_ONE ? "one" : "any", "choices" => choices }
  end

  def line(line)
    { "name" => line.name, "detail" => line.detail.presence, "price" => line.price.amount_minor, "quantity" => line.quantity }
  end

  def sale(sale)
    {
      **amounts(sale),
      **place(sale),
      "id" => sale.id,
      "object" => "till_sale",
      "url" => url(sale.code),
      "status" => sale.status.to_s.delete_prefix("TILL_SALE_STATUS_").downcase,
      "lines" => sale.lines.map { line(it) },
      "confirmation" => sale.confirmation,
      "order" => sale.order_id.presence,
      "created" => sale.created_at.seconds,
      "expires" => sale.expires_at.seconds,
      "paid" => sale.paid_at&.seconds,
      "paid_with" => sale.paid_with.presence&.downcase,
      "taken_by" => sale.taken_by.presence,
      "reward" => sale.reward_used && reward(sale),
      "taxes" => TaxPresenter.amounts(sale.taxes),
      "tax_added" => sale.tax_added
    }
  end

  def place(sale)
    { "register" => sale.register_name.presence,
      "location" => sale.location_name.presence && { "name" => sale.location_name, "address" => sale.location_address } }
  end

  def reward(sale)
    { "used" => sale.reward_used.amount_minor, "earned" => sale.reward_earned.amount_minor, "stamps" => sale.stamps_earned }
  end

  def amounts(sale)
    { "subtotal" => sale.subtotal.amount_minor, "tip" => sale.tip&.amount_minor, "discount" => sale.discount&.amount_minor.to_i,
      "total" => sale.total.amount_minor, "refunded" => sale.refunded&.amount_minor.to_i,
      "currency" => sale.subtotal.currency.downcase }
  end

  def day(day)
    amounts = %w[taken discounts tips rewards refunded fees from_balance from_card].to_h { [it, day[it].amount_minor] }
    { "object" => "till_day", "sales" => day.sales, "currency" => day.taken.currency.downcase, **amounts,
      "hours" => day.hours.to_a,
      "items" => day.items.map { { "name" => it.name, "quantity" => it.quantity, "amount" => it.amount.amount_minor } },
      "people" => people(day.people) }
  end

  def people(people)
    people.map do |person|
      { "name" => person.name.presence, "sales" => person.sales, "amount" => person.amount.amount_minor,
        "tips" => person.tips.amount_minor }
    end
  end

  # money: false for a cashier, who learns what was counted and not what the shop took.
  def closing(closing, money:)
    facts = { "id" => closing.id.presence, "object" => "till_closing", "number" => closing.number,
              "register" => closing.register_name.presence, "location" => closing.location_name.presence,
              "opened" => closing.opened_at&.seconds, "closed" => closing.closed_at&.seconds,
              "closed_by" => closing.closed_by.presence, "sales" => closing.sales, "refunds" => closing.refunds,
              "currency" => closing.taken.currency.downcase, "money" => nil }
    money ? facts.merge("money" => closing_money(closing)) : facts
  end

  def closing_money(closing)
    amounts = %w[taken discounts tips rewards refunded fees from_balance from_card].to_h { [it, closing[it].amount_minor] }
    { **amounts, "taxes" => TaxPresenter.amounts(closing.taxes), "people" => people(closing.people) }
  end

  # The customer's page, on the same site as payment links.
  def url(code) = URI.join(ENV.fetch("PAYMENT_LINK_BASE_URL", "http://localhost:3000/pay"), "/t/#{code}").to_s
end
