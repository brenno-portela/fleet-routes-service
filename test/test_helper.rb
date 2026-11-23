# frozen_string_literal: true

ENV['RAILS_ENV'] ||= 'test'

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

CreateRoutes.new.migrate(:up)
CreateRouteStops.new.migrate(:up)
CreateStopAttendances.new.migrate(:up)
CreateVisitEvents.new.migrate(:up)

ActionDispatch::IntegrationTest.app = Rails.application

module DatabaseCleaner
  def before_setup
    super
    Route.destroy_all
    VisitEvent.destroy_all
  end
end

class Minitest::Test
  include DatabaseCleaner
end
