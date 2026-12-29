# frozen_string_literal: true

# A shop's customers and messages as the dashboard sees them. name and email
# are null for a customer who has not shared them, or a reader who may not see.
module CustomerPresenter
  module_function

  def page(found)
    { "customers" => found.customers.map { customer(it) }, "has_more" => found.has_more, "total" => found.total,
      "groups" => groups(found.groups), "lapsed_days" => found.lapsed_days, "month" => found.month, "complete" => found.complete,
      "weeks" => found.weeks.map { { "starts_on" => it.starts_on, "customers" => it.customers, "returning" => it.returning } } }
  end

  def one(found)
    { "customer" => customer(found.customer), "lapsed_days" => found.lapsed_days,
      "visits" => found.visits.map do |visit|
        { "order_id" => visit.order_id, "at" => BillingPresenter.time(visit.at), "paid" => BillingPresenter.money(visit.paid),
          "returned_minor" => visit.returned_minor }
      end,
      "messages" => found.messages.map do |message|
        { "id" => message.id, "title" => message.title, "body" => message.body, "automatic" => message.automatic,
          "sent_at" => BillingPresenter.time(message.sent_at), "followed" => message.followed }
      end }
  end

  def customer(row)
    { "id" => row.id, "code" => row.code, "name" => row.name.presence, "email" => row.email.presence,
      "group" => row.group.downcase, "visits" => row.visits, "spent" => BillingPresenter.money(row.spent),
      "first_visit_at" => BillingPresenter.time(row.first_visit_at), "last_visit_at" => BillingPresenter.time(row.last_visit_at),
      "shared" => row.shared, "messages" => row.messages, "reachable" => row.reachable }
  end

  def notes(notes, names) = notes.map { note(it, names[it.written_by]) }

  def note(note, written_by)
    { "id" => note.id, "body" => note.body, "written_by" => written_by, "created_at" => BillingPresenter.time(note.created_at) }
  end

  def groups(groups)
    groups.to_h { [it.name.downcase, { "count" => it.count, "agreed" => it.agreed, "reachable" => it.reachable }] }
  end

  def campaigns(found)
    { "campaigns" => found.campaigns.map { campaign(it) }, "groups" => groups(found.groups), "lapsed_days" => found.lapsed_days }
  end

  def campaign(row)
    { "id" => row.id, "automatic" => row.automatic, "audience" => row.audience.downcase,
      "after_visits" => row.after_visits.nonzero?, "customer_id" => row.customer_id.presence, "title" => row.title,
      "body" => row.body, "payment_link_id" => row.payment_link_id.presence, "status" => row.status.downcase, "sent" => row.sent,
      "came_back" => row.came_back, "sales" => BillingPresenter.money(row.sales),
      "created_at" => BillingPresenter.time(row.created_at), "last_sent_at" => BillingPresenter.time(row.last_sent_at) }
  end
end
