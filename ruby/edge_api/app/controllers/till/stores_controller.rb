# frozen_string_literal: true

module Till
  # The shop's own online store.
  # GET  /till/store        {store: null} until it is set up
  # POST /till/store        any of the fields of StorePresenter.store; what is left out stays as it is
  # POST /till/store/pause  {minutes}: no new orders for a while; 0 takes them again
  # POST /till/store/prep   {minutes}: how long an order takes right now
  class StoresController < BaseController
    self.write_permission = "till.sell"

    TEXTS = { slug: :slug, about: :about, address: :address, pickup_note: :pickup_note, photo: :photo_id, location: :location_id,
              time_zone: :time_zone }.freeze
    NUMBERS = %i[prep_minutes slot_minutes slot_limit days_ahead].freeze
    MAX_RANGES = 21
    MAX_DATES = 60

    # Whoever stands at the counter may say how busy it is; the rest is for managers.
    before_action(only: :update) { allowed!(%w[payments.manage]) }

    def show = render_store(store.get_store(V1::GetStoreRequest.new(merchant_id:), deadline:))

    def update
      texts = TEXTS.filter_map { |given, field| [field, params[given].to_s] if params.key?(given) }.to_h
      numbers = NUMBERS.select { params.key?(it) }.to_h { [it, minutes(it)] }
      published = { "true" => true, "false" => false }[params[:published].to_s]
      request = V1::SaveStoreRequest.new(merchant_id:, hours: (hours if params.key?(:hours)),
                                         closed: (closed if params.key?(:closed_dates)),
                                         **texts, **numbers, **{ published: }.compact)
      render_store(store.save_store(request, deadline:))
    end

    def pause = render_store(store.pause_store(V1::PauseStoreRequest.new(merchant_id:, minutes: minutes(:minutes)), deadline:))

    def prep
      render_store(store.set_store_prep(V1::SetStorePrepRequest.new(merchant_id:, minutes: minutes(:minutes)), deadline:))
    end

    private

    def store = CoreClient.store
    def render_store(store) = render(json: { "object" => "store_settings", "store" => StorePresenter.store(store) })

    # Being busy is not a change to the business.
    def record_dashboard_action = action_name == "update" ? super : nil

    # core checks what they mean. slot_limit null is no limit, which core knows as 0.
    def minutes(name)
      value = integer_param(name, required: name != :slot_limit).to_i
      value.between?(0, 10_000) ? value : raise(bad(name))
    end

    # [{day, opens, closes}], in minutes after midnight
    def hours
      given = params[:hours]
      fine = given.is_a?(Array) && given.size <= MAX_RANGES && given.all? do |range|
        range.is_a?(ActionController::Parameters) && [range[:opens], range[:closes]].all? { it.is_a?(Integer) && it.between?(0, 1440) }
      end
      raise bad(:hours) unless fine

      V1::StoreHours.new(ranges: given.map { V1::OpeningHours.new(day: it[:day].to_s, opens: it[:opens], closes: it[:closes]) })
    end

    def closed
      given = params[:closed_dates]
      raise bad(:closed_dates) unless given.is_a?(Array) && given.size <= MAX_DATES && given.all?(String)

      V1::StoreDates.new(dates: given)
    end

    def bad(name) = api_error(400, "invalid_request_error", "parameter_invalid", "#{name} is not valid", param: name.to_s)
  end
end
