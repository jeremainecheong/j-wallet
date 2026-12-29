# frozen_string_literal: true

# Support's inbox: questions from the help centre, and answering them.
class OpsHelpController < ApplicationController
  include OpsWriting

  WORDS = { role: "Your role can read, but not answer.", missing: "We could not find that conversation." }.freeze

  def index
    found = call(:list_help_requests, V1::ListHelpRequestsRequest.new(staff:, state: text(:state).presence || "OPEN",
                                                                      cursor: text(:cursor)))
    render json: { requests: found.requests.map { HelpJson.for_staff(it) }, next: found.next_cursor.presence,
                   open_count: found.open_count }
  end

  def show = shown(:get_help_request, V1::GetHelpRequestRequest.new(staff:, request_id: text(:id)))

  def answer
    shown(:answer_help_request, V1::AnswerHelpRequestRequest.new(staff:, request_id: text(:id), id: text(:key),
                                                                 body: text(:body), internal: params[:internal] == true))
  end

  def close = shown(:close_help_request, V1::CloseHelpRequestRequest.new(staff:, request_id: text(:id)))

  private

  def shown(name, request) = render(json: HelpJson.for_staff(call(name, request)))
  def call(name, request) = CoreClient.help_desk.public_send(name, request, deadline: CoreClient.deadline)
end
