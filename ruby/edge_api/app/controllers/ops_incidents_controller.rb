# frozen_string_literal: true

# Staff write on the public status page.
class OpsIncidentsController < ApplicationController
  include OpsWriting

  WORDS = { closed: "This is already over. Open a new one if it is back." }.freeze

  def create
    fields = { id: text(:key), kind: text(:kind), title: text(:title), level: text(:level), body: text(:body),
               components: Array(params[:components]).first(20).map(&:to_s) }
    written(CoreClient.status.open_incident(V1::OpenIncidentRequest.new(staff:, **fields, **times),
                                            deadline: CoreClient.deadline))
  end

  def update
    request = V1::UpdateIncidentRequest.new(staff:, id: text(:key), incident_id: text(:id), stage: text(:stage),
                                            body: text(:body))
    written(CoreClient.status.update_incident(request, deadline: CoreClient.deadline))
  end

  private

  # The next visitor to the public page should see it.
  def written(incident)
    Rails.cache.delete("status-page")
    render json: StatusJson.incident(incident)
  end

  def times = { starts_at_unix: params[:starts_at].to_i, ends_at_unix: params[:ends_at].to_i }
end
