# frozen_string_literal: true

# Loaded only by packwerk (bundle exec packwerk check), which discovers each
# pack's constants from a Rails application's autoload paths. Core does not
# run on Rails; this application exists to describe its load paths.
require "logger"
require "rails"

module JwalletCorePackwerk
  class Application < Rails::Application
    config.root = File.expand_path("..", __dir__)
    config.eager_load = false
    config.logger = Logger.new(nil)
    config.autoload_paths += Dir[File.join(config.root, "packs/*/app/{public,services}")]
  end
end

Rails.application.initialize!
