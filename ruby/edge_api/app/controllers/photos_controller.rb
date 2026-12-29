# frozen_string_literal: true

# GET /photos/:id: a product's picture, for anyone. A photo never changes, so it can be kept for good.
class PhotosController < ActionController::API
  def show
    photo = CoreClient.till.get_product_photo(Jwallet::Core::V1::GetProductPhotoRequest.new(id: params[:id].to_s),
                                              deadline: CoreClient.deadline)
    response.headers["Cache-Control"] = "public, max-age=31536000, immutable"
    response.headers["X-Content-Type-Options"] = "nosniff"
    send_data photo.image, type: photo.type, disposition: "inline"
  rescue GRPC::NotFound
    head :not_found
  rescue GRPC::BadStatus
    head :service_unavailable
  end
end
