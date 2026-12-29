# frozen_string_literal: true

require "json"

# Rack middleware that keeps the merchant API's error envelope on requests
# that fail before a controller runs: a body that is not valid JSON or form
# data, and anything Rails would answer with its own error page. Only /v1 is
# touched; GraphQL has its own error format.
class ErrorEnvelope
  UNREADABLE = [ActionDispatch::Http::Parameters::ParseError, ActionController::BadRequest, Rack::QueryParser::InvalidParameterError,
                Rack::QueryParser::ParameterTypeError].freeze

  # The one place the error body is shaped. request_id matches the
  # X-Request-Id response header and the logs.
  def self.body(type:, code:, message:, request_id:, param: nil)
    { error: { type:, code:, message:, param:, request_id: }.compact }
  end

  def initialize(app)
    @app = app
  end

  def call(env)
    @app.call(env)
  rescue StandardError => e
    raise unless env["PATH_INFO"].to_s.start_with?("/v1/")

    request_id = env["action_dispatch.request_id"]
    return unreadable(request_id) if UNREADABLE.any? { e.is_a?(it) }

    Rails.logger.error("#{e.class}: #{e.message}\n#{e.backtrace&.first(10)&.join("\n")}")
    respond(500, type: "api_error", code: "internal_error", message: "internal error", request_id:)
  end

  private

  def unreadable(request_id)
    respond(400, type: "invalid_request_error", code: "body_invalid", request_id:,
                 message: "the request could not be parsed; send valid JSON or form data with a matching Content-Type")
  end

  def respond(status, **)
    [status, { "content-type" => "application/json; charset=utf-8" }, [JSON.generate(self.class.body(**))]]
  end
end
