# frozen_string_literal: true

require_relative 'boot'

require 'rails'
require 'active_record/railtie'
require 'action_controller/railtie'

Bundler.require(*Rails.groups)

module FleetRoutesService
  class Application < Rails::Application
    config.load_defaults 7.1
    config.api_only = true
    config.time_zone = 'America/Sao_Paulo'
    config.i18n.default_locale = :'pt-BR'
    config.eager_load = ENV['RAILS_ENV'] == 'production'
  end
end
