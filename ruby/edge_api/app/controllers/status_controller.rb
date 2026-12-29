# frozen_string_literal: true

# What the public status page shows, for anyone who asks. Answers are shared
# for a few seconds, so a crowd that comes to look during an incident adds no
# load. When core cannot answer, the last thing it said is given again, marked
# stale, and the page says that it cannot tell how things are now.
class StatusController < ApplicationController
  FRESH = 15.seconds
  KEPT = 7.days
  PATIENCE = 3

  def show
    response.headers["cache-control"] = "public, max-age=#{FRESH.to_i}"
    page = Rails.cache.fetch("status-page", expires_in: FRESH, race_condition_ttl: 5.seconds) { ask }
    render json: page
  rescue GRPC::BadStatus => e
    Rails.logger.warn("status page: #{e.class}")
    last = Rails.cache.read("status-page:last")
    render json: last ? { **last, stale: true } : { stale: true }, status: last ? :ok : :service_unavailable
  end

  private

  def ask
    found = CoreClient.status.get_status(Jwallet::Core::V1::GetStatusRequest.new, deadline: Time.now + PATIENCE)
    StatusJson.page(found).tap { Rails.cache.write("status-page:last", it, expires_in: KEPT) }
  end
end
