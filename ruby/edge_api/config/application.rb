# frozen_string_literal: true

require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
# require "active_job/railtie"
# require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
# require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module EdgeApi
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])
    # Middleware outlives a code reload, so it is loaded once, by hand (below).
    Rails.autoloaders.main.ignore(Rails.root.join("app/lib/error_envelope.rb"))

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Only loads a smaller set of middleware suitable for API only apps.
    # Middleware like session, flash, cookies can be added back manually.
    # Skip views, helpers and assets when generating a new resource.
    config.api_only = true

    # Outermost, so it also times and records requests that fail in Rails.
    config.middleware.insert_before 0, Jwallet::Telemetry::Rack

    # Next, so that turning a request away costs next to nothing.
    require_relative "../app/lib/overload"
    config.middleware.insert_after Jwallet::Telemetry::Rack, Overload,
                                   max_waiting: Integer(ENV.fetch("MAX_WAITING_REQUESTS", 100))

    # Innermost, so /v1 requests that fail before their controller runs still
    # answer with the API's error envelope.
    require_relative "../app/lib/error_envelope"
    config.middleware.use ErrorEnvelope

    # Shared by API-key lookups and rate limits, so every Puma process and
    # replica sees the same counters. Falls back to per-process memory.
    # If Redis fails, reads miss and writes are dropped (keys are re-checked
    # with core, rate limits stop counting) rather than failing requests.
    redis_errors = lambda do |method:, returning:, exception:|
      Rails.logger.warn("redis #{method} failed, returning #{returning.inspect}: #{exception.class}")
    end
    config.cache_store = if ENV["REDIS_URL"].present?
                           [:redis_cache_store, { url: ENV["REDIS_URL"], namespace: "edge_api", error_handler: redis_errors }]
                         else
                           :memory_store
                         end
  end
end
