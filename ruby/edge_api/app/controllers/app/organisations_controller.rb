# frozen_string_literal: true

module App
  # POST /app/organisations (name, Idempotency-Key header),
  # PATCH /app/organisations/:id (name).
  class OrganisationsController < BaseController
    def create
      key = request.headers["Idempotency-Key"].presence || SecureRandom.uuid
      created = accounts.create_organisation(
        V1::CreateOrganisationRequest.new(user_id:, idempotency_key: key, name: string_param(:name)), deadline:
      )
      render json: TeamPresenter.organisation(created), status: :created
    end

    def update
      actor = V1::OrganisationActor.new(user_id:, organisation_id: params[:id].to_s)
      renamed = accounts.rename_organisation(V1::RenameOrganisationRequest.new(actor:, name: string_param(:name)), deadline:)
      render json: TeamPresenter.organisation(renamed)
    end
  end
end
