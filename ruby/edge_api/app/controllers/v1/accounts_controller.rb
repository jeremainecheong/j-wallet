# frozen_string_literal: true

module V1
  # GET /v1/account: the merchant's onboarding state and what is still due.
  # POST /v1/account/onboarding_link: a fresh single-use Stripe onboarding
  # link. The first call also submits the application (legal_name and
  # support_email required); later calls only need return_url, if any.
  # Merchants can take payments only once charges_enabled is true.
  class AccountsController < BaseController
    self.write_permission = "account.manage"

    APPLICATION = %w[business_type country first_name last_name].freeze

    def show
      render_resource(AccountPresenter.call(merchant_id, MerchantOnboarding.get(merchant_id)))
    end

    def onboarding_link
      submitted = MerchantOnboarding.get(merchant_id).submitted
      link = MerchantOnboarding.link(merchant_id, **link_args(submitted))
      render_resource({ "object" => "account_link", "url" => link["url"], "expires_at" => link["expires_at"] },
                      status: :created)
    end

    private

    def link_args(submitted)
      args = { submit: !submitted, legal_name: params[:legal_name].to_s, email: params[:support_email].to_s }
      %w[legal_name support_email].each do |field|
        next if submitted || params[field].present?

        raise api_error(400, "invalid_request_error", "parameter_missing", "#{field} is required", param: field)
      end
      APPLICATION.each { |field| args[field.to_sym] = params[field].to_s if params[field].present? }
      url_args.merge(args)
    end

    # Where Stripe sends the merchant back; refresh_url (an expired link)
    # defaults to return_url.
    def url_args
      urls = %w[return_url refresh_url].filter_map do |field|
        next if params[field].blank?
        unless params[field].to_s.match?(%r{\Ahttps?://\S+\z})
          raise api_error(400, "invalid_request_error", "parameter_invalid", "#{field} must be an http(s) URL", param: field)
        end

        [field.to_sym, params[field].to_s]
      end.to_h
      urls[:refresh_url] ||= urls[:return_url] if urls[:return_url]
      urls
    end
  end
end
