# frozen_string_literal: true

module Till
  # POST /till/photos {image}, base64. Returns the id to save an item with. Seen at GET /photos/:id.
  class PhotosController < BaseController
    self.write_permission = "payments.manage"

    MAX_BASE64 = 560_000 # core takes 400 kB

    def create
      image = params[:image]
      raise bad_image unless image.is_a?(String) && image.length <= MAX_BASE64

      request = V1::AddProductPhotoRequest.new(merchant_id:, image: Base64.strict_decode64(image))
      render json: { "id" => till.add_product_photo(request, deadline:).photo_id, "object" => "product_photo" }
    rescue ArgumentError
      raise bad_image
    end

    private

    # The item it is for is noted when it is saved.
    def record_dashboard_action = nil

    def bad_image
      api_error(400, "invalid_request_error", "parameter_invalid", "image must be a picture of at most 400 kB, in base64",
                param: "image")
    end
  end
end
