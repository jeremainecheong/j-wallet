# frozen_string_literal: true

module Till
  # Who stands at the till.
  # POST   /till/person {id, pin}  someone types their PIN: {token, person}
  # DELETE /till/person            they leave it
  # POST   /till/clock {working}   they start or end work
  class PeopleController < BaseController
    self.write_permission = "till.sell"

    def create
      request = V1::SignInTillRequest.new(merchant_id:, within:, register_id: place.register_id, person_id: params[:id].to_s,
                                          pin: params[:pin].to_s)
      answer = till.sign_in_till(request, deadline:)
      render json: { "object" => "till_sign_in", "token" => answer.token, "person" => TillPresenter.person(answer.person) }
    end

    def destroy
      till.sign_out_till(V1::SignOutTillRequest.new(merchant_id:, staff_token: place.staff_token), deadline:)
      render json: { "object" => "till_sign_in", "person" => nil }
    end

    def clock
      answer = till.clock_till(V1::ClockTillRequest.new(merchant_id:, place:, working: params[:working].to_s == "true"),
                               deadline:)
      render json: { "object" => "till_clock", "started" => answer.started_at&.seconds, "ended" => answer.ended_at&.seconds }
    end

    private

    # People come and go all day; the team's history is for changes to the business.
    def record_dashboard_action = nil
  end
end
