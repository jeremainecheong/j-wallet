# frozen_string_literal: true

module App
  # What the team remembers about a customer. Only the team sees it.
  #
  #   POST    .../customers/:customer_id/notes  body
  #   DELETE  .../customers/:customer_id/notes/:id  gone for good
  class CustomerNotesController < BaseController
    before_action { @organisation = require_permission!(CustomersController::CONTACTS) }

    def create
      request = V1::AddCustomerNoteRequest.new(merchant_id:, customer_id: params[:customer_id].to_s, user_id:,
                                               body: string_param(:body))
      note = CoreClient.customers.add_customer_note(request, deadline:)
      render json: CustomerPresenter.note(note, nil), status: :created
    end

    def destroy
      CoreClient.customers.remove_customer_note(V1::RemoveCustomerNoteRequest.new(merchant_id:, note_id: params[:id].to_s),
                                                deadline:)
      head :no_content
    end

    private

    def merchant_id = merchant_of(@organisation)
  end
end
