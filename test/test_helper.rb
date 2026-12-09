# frozen_string_literal: true

ENV['RAILS_ENV'] ||= 'test'

# Cobertura: precisa iniciar antes de carregar a aplicação. Só gera relatório (sem mínimo) por enquanto.
require 'simplecov'
SimpleCov.start do
  enable_coverage :branch
  add_filter '/test/'
  add_filter '/db/'
  add_filter '/config/'
  add_group 'Controllers', 'app/controllers'
  add_group 'Models', 'app/models'
  add_group 'Services', 'app/services'
  add_group 'Serializers', 'app/serializers'
end

require_relative '../config/environment'
require 'minitest/autorun'
require 'minitest/pride'

ActiveRecord::Base.logger = nil
ActiveRecord::Migration.verbose = false

# Banco SQLite em memória: o schema é recriado a cada processo de teste
require_relative '../db/migrate/20261110000001_create_routes'
require_relative '../db/migrate/20261110000002_create_route_stops'
require_relative '../db/migrate/20261110000003_create_stop_attendances'
require_relative '../db/migrate/20261110000004_create_visit_events'
require_relative '../db/migrate/20261110000005_add_actual_distance_and_external_id_to_routes'
require_relative '../db/migrate/20261110000006_add_sensor_fields_to_visit_events'
require_relative '../db/migrate/20261209000100_rename_routes_tables_to_rotas'

CreateRoutes.new.migrate(:up)
CreateRouteStops.new.migrate(:up)
CreateStopAttendances.new.migrate(:up)
CreateVisitEvents.new.migrate(:up)
AddActualDistanceAndExternalIdToRoutes.new.migrate(:up)
AddSensorFieldsToVisitEvents.new.migrate(:up)
RenameRoutesTablesToRotas.new.migrate(:up)

ActionDispatch::IntegrationTest.app = Rails.application

module DatabaseCleaner
  def before_setup
    super
    Rotas::Route.destroy_all
    Rotas::VisitEvent.destroy_all
  end
end

class Minitest::Test
  include DatabaseCleaner
end

# Conta as consultas SQL de um bloco, ignorando SCHEMA e TRANSACTION (leituras em cache contam como consulta)
module QueryCounter
  IGNORED_QUERY_NAMES = %w[SCHEMA TRANSACTION].freeze

  def count_queries(&)
    count = 0
    counter = lambda do |*, payload|
      count += 1 unless IGNORED_QUERY_NAMES.include?(payload[:name])
    end

    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
    count
  end
end
