# frozen_string_literal: true

module V1
  # Any /v1 path or method that is not in the API: a JSON 404, not Rails' page.
  # No key is needed, so a typo in the path is not reported as a bad key.
  class UnknownRoutesController < BaseController
    skip_before_action :authenticate_merchant!

    def show
      raise api_error(404, "invalid_request_error", "route_not_found",
                      "#{request.request_method} #{request.path} is not part of this API; see the API reference")
    end
  end
end
