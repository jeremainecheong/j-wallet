# frozen_string_literal: true

module App
  # GET   /app/organisations/:organisation_id/staff_settings  {clock, share_tips}
  # PATCH                                                     change them, for sales from now on
  # GET   /app/organisations/:organisation_id/staff_report    from, to (unix seconds, at most 35 days), location:
  #       what each person sold, worked and got in tips
  class StaffSettingsController < BaseController
    include UnixTimes

    before_action { @organisation = require_permission!(*(request.get? ? %w[business.view location.run] : %w[team.manage])) }

    def show
      answer = CoreClient.staff.get_staff_settings(V1::GetStaffSettingsRequest.new(merchant_id:), deadline:)
      render json: StaffPresenter.settings(answer)
    end

    def update
      settings = V1::StaffSettings.new(clock: on?(:clock), share_tips: on?(:share_tips))
      answer = CoreClient.staff.set_staff_settings(V1::SetStaffSettingsRequest.new(merchant_id:, settings:), deadline:)
      record("staff.rules_changed")
      render json: StaffPresenter.settings(answer)
    end

    def report
      request = V1::GetTillPeopleRequest.new(merchant_id:, within: @organisation.within, from: time_param(:from),
                                             to: time_param(:to), location_id: string_param(:location))
      render json: list(CoreClient.till.get_till_people(request, deadline:).people.map { StaffPresenter.report(it) })
    end

    private

    def on?(name) = params[name].to_s == "true"
    def merchant_id = merchant_of(@organisation)
  end
end
