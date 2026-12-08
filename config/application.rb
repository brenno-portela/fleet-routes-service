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

    # Não há config/environments/: o que o Rails geraria lá fica aqui.
    # Em staging/produção: eager load, sem dump de schema (o contêiner não grava em db/) e log em stdout.
    deployed = %w[staging production].include?(Rails.env)

    config.eager_load = deployed
    config.active_record.dump_schema_after_migration = !deployed

    if ENV['RAILS_LOG_TO_STDOUT'].present?
      config.logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new($stdout))
      config.log_level = ENV.fetch('RAILS_LOG_LEVEL', 'info')
    end
  end
end
