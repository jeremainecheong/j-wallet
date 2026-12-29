# frozen_string_literal: true

module Mutations
  # Base for what a buyer does with their own data: one call to core, whose
  # refusals become errors.
  class PersonalDataMutation < BaseMutation
    private

    def ask(limit, name, request)
      return refused("RATE_LIMITED", "Too many tries. Wait a few minutes and try again.") unless within_limit?(limit)

      yield core.personal_data.public_send(name, request, deadline: core_deadline)
    rescue GRPC::BadStatus => e
      refused(*PersonalData.refusal(e))
    end

    def refused(code, message) = { errors: [user_error(code, message)] }

    def confirmed(confirmation_id, code)
      Jwallet::Core::V1::ConfirmPersonalDataActionRequest.new(buyer_id: buyer_id!, confirmation_id:, code: code.gsub(/\s/, ""))
    end
  end
end
