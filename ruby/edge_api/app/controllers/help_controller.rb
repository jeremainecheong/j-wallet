# frozen_string_literal: true

# The help centre's contact form, and the conversation behind the link we
# mail. Only the web server calls these. The link's secret comes in the body,
# so it stays out of URLs and the logs that keep them.
class HelpController < ApplicationController
  include WebServerOnly

  V1 = Jwallet::Core::V1

  before_action :keep_shared_demo!, except: :open
  before_action -> { within!(:help_question) }, only: :create
  before_action -> { within!(:help_link) }, only: %i[open reply]

  rescue_from GRPC::BadStatus, with: :core_refused

  def create
    request = V1::AskForHelpRequest.new(id: text(:key), email: text(:email), name: text(:name), topic: text(:topic),
                                        body: text(:body))
    render json: { reference: CoreClient.help_desk.ask_for_help(request, deadline: CoreClient.deadline).reference },
           status: :created
  end

  def open
    request = V1::OpenHelpLinkRequest.new(secret: text(:secret))
    render json: HelpJson.for_customer(CoreClient.help_desk.open_help_link(request, deadline: CoreClient.deadline))
  end

  def reply
    request = V1::ReplyByLinkRequest.new(secret: text(:secret), id: text(:key), body: text(:body))
    render json: HelpJson.for_customer(CoreClient.help_desk.reply_by_link(request, deadline: CoreClient.deadline))
  end

  private

  def text(name) = params[name].to_s.dup.force_encoding(Encoding::UTF_8).scrub[0, 4_100]

  def keep_shared_demo!
    refuse(:forbidden, "SHARED_DEMO", SharedDemo::MESSAGE) if SharedDemo.on?
  end

  def within!(limit)
    return if AddressLimits.allow?(limit, client_ip)

    refuse(:too_many_requests, "TOO_MANY", "That is a lot of messages. Wait a while and try again.")
  end

  def core_refused(error)
    case error
    when GRPC::NotFound then refuse(:not_found, "NOT_FOUND", "This link does not open anything.")
    when GRPC::ResourceExhausted then refuse(:too_many_requests, "TOO_MANY", error.details.upcase_first)
    when GRPC::InvalidArgument then refuse(:unprocessable_content, "INVALID", error.details.upcase_first)
    else
      Rails.logger.warn("help call failed: #{error.class}")
      refuse(:service_unavailable, "RETRY", "We could not send that. Try again.")
    end
  end
end
