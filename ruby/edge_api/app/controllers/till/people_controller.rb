# frozen_string_literal: true

module Till
  # Who stands at the till.
  # POST   /till/person {id, pin}  someone types their PIN: {token, person}
  # DELETE /till/person            they leave it
  class PeopleController < BaseController
    self.write_permission = "till.sell"

    def create
      request = V1::SignInTillRequest.new(merchant_id:, register_id: place.register_id, person_id: params[:id].to_s,
                                          pin: params[:pin].to_s)
      answer = till.sign_in_till(request, deadline:)
      render json: { "object" => "till_sign_in", "token" => answer.token, "person" => TillPresenter.person(answer.person) }
    end

    def destroy
      till.sign_out_till(V1::SignOutTillRequest.new(merchant_id:, staff_token: place.staff_token), deadline:)
      render json: { "object" => "till_sign_in", "person" => nil }
    end

    private

    # People come and go all day; the team's history is for changes to the business.
    def record_dashboard_action = nil
  end
end
