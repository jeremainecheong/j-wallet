# frozen_string_literal: true

module V1
  # GET /v1/disputes, GET /v1/disputes/:id,
  # POST /v1/disputes/:id (evidence[field]=text, submit=true),
  # POST /v1/disputes/:id/close (reason): the merchant's side of a chargeback.
  #
  # Evidence is saved in core as a draft while the dispute needs a response;
  # submit=true then asks DisputeWorkflow to send the saved draft to Stripe
  # (it also submits the draft by itself an hour before the deadline). Close
  # accepts the dispute: the merchant concedes and keeps no claim to the
  # money. Both run asynchronously; listen for dispute.updated and
  # dispute.closed, or poll GET /v1/disputes/:id.
  class DisputesController < BaseController
    self.write_permission = "payments.manage"

    RESPONDABLE = %w[NEEDS_RESPONSE WARNING_NEEDS_RESPONSE].freeze

    def index
      page = disputes.list_disputes(
        V1::ListDisputesRequest.new(merchant_id:, limit: integer_param(:limit, required: false) || 0,
                                    starting_after: params[:starting_after].to_s), deadline:
      )
      render json: { object: "list", url: v1_disputes_path, has_more: page.has_more,
                     data: page.disputes.map { |dispute| versioned(DisputePresenter.call(dispute)) } }
    end

    def show
      render_resource(DisputePresenter.call(own_dispute!))
    end

    def update
      dispute = own_dispute!
      evidence = evidence_param
      unless evidence.nil?
        request = V1::SaveDisputeEvidenceRequest.new(idempotency:, dispute_id: dispute.id, evidence:)
        dispute = disputes.save_dispute_evidence(request, deadline:).dispute
      end
      if submit?
        respondable!(dispute)
        DisputeWorkflows.submit_evidence(dispute, actor: "merchant:#{merchant_id}")
      end
      render_resource(DisputePresenter.call(dispute))
    end

    def close
      dispute = own_dispute!
      respondable!(dispute)
      DisputeWorkflows.accept(dispute, actor: "merchant:#{merchant_id}", reason: params[:reason].to_s.presence)
      render_resource(DisputePresenter.call(dispute))
    end

    private

    def disputes = CoreClient.disputes
    def deadline = CoreClient.deadline

    # Another merchant's dispute is reported as missing.
    def own_dispute!
      dispute = disputes.get_dispute(V1::GetDisputeRequest.new(dispute_id: params[:id].to_s), deadline:).dispute
      return dispute if dispute.merchant_id == merchant_id

      raise api_error(404, "invalid_request_error", "resource_missing", "dispute #{params[:id]} not found", param: "id")
    rescue GRPC::InvalidArgument
      raise api_error(404, "invalid_request_error", "resource_missing", "dispute #{params[:id]} not found", param: "id")
    end

    def respondable!(dispute)
      return if RESPONDABLE.include?(dispute.status) && dispute.evidence_submitted_at.blank? && dispute.disposition.blank?

      raise api_error(409, "invalid_request_error", "dispute_not_respondable",
                      "dispute #{dispute.id} is #{dispute.status.downcase} and no longer takes a response")
    end

    # nil when the request has no evidence; a Hash of field => text otherwise.
    def evidence_param
      raw = params[:evidence]
      return nil if raw.nil?
      unless raw.is_a?(ActionController::Parameters)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "evidence must be a hash of fields to text",
                        param: "evidence")
      end

      raw.to_unsafe_h.transform_values(&:to_s)
    end

    def submit? = ActiveModel::Type::Boolean.new.cast(params[:submit]) == true
  end
end
