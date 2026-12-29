# frozen_string_literal: true

# A conversation with support, as its owner and as staff see it.
module HelpJson
  module_function

  def for_customer(found)
    messages = found.messages.map { { id: it.id, author: it.author, body: it.body, at: time(it.created_at_unix) } }
    { reference: found.reference, topic: found.topic, state: found.state, created_at: time(found.created_at_unix), messages: }
  end

  def for_staff(found)
    messages = found.messages.map do |said|
      { id: said.id, author: said.author, body: said.body, at: time(said.created_at_unix), internal: said.internal,
        staff_name: said.staff_name }
    end
    customers = found.customers.map { { kind: it.customer.kind, id: it.customer.id, name: it.name } }
    { **for_customer(found), id: found.id, since: time(found.state_since_unix), email: found.email, name: found.name,
                             address_confirmed: found.address_confirmed, messages:, customers: }
  end

  def time(unix) = Time.at(unix).utc.iso8601
end
