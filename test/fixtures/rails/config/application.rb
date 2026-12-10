require_relative "boot"

require "rails"
require "action_controller/railtie"

Bundler.require(*Rails.groups)

module Fixture
  class Application < Rails::Application
    config.load_defaults Rails::VERSION::STRING.to_f
    config.secret_key_base = "test-fixture-not-a-secret"
    config.logger = Logger.new(nil)
    config.eager_load = false
  end
end
