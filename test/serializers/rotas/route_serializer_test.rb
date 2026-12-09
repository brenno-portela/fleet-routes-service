# frozen_string_literal: true

require 'test_helper'

class Rotas::RouteSerializerTest < Minitest::Test
  include QueryCounter

  STOP_LAT = -23.55052
  STOP_LNG = -46.633308

  def setup
    @route = Rotas::Route.create!(
      name: 'Rota', seller_uid: 'seller_1', status: Rotas::Route::STATUS_ASSIGNED, due_date: Date.new(2026, 12, 8),
      estimated_distance_meters: 1_000, actual_distance_meters: 1_200.5
    )
    @stop = @route.route_stops.create!(
      customer_id: 'cust_1', customer_name: 'Cliente 1', latitude: STOP_LAT, longitude: STOP_LNG, order: 1,
      status: Rotas::RouteStop::STATUS_VISITED
    )
    @route.route_stops.create!(
      customer_id: 'cust_2', customer_name: 'Cliente 2', latitude: -23.56, longitude: -46.64, order: 2,
      status: Rotas::RouteStop::STATUS_PENDING
    )
  end

  def test_summary_includes_distance_counts_and_execution_flag
    json = Rotas::RouteSerializer.render(preloaded_route, detailed: false)

    assert_in_delta 1_200.5, json[:actual_distance_meters], 0.001
    assert_equal 2, json[:stops_count]
    assert_equal 1, json[:visited_stops_count]
    assert_equal 50, json[:completion_percent]
    assert_equal true, json[:recorded_execution]
    refute json.key?(:stops)
    refute json.key?(:telemetry)
  end

  def test_recorded_execution_is_false_for_untouched_route
    route = Rotas::Route.create!(name: 'Nova', seller_uid: 'seller_2', status: Rotas::Route::STATUS_ASSIGNED)

    assert_equal false, Rotas::RouteSerializer.render(route, detailed: false)[:recorded_execution]
  end

  def test_recorded_execution_is_true_with_only_gps_events
    route = Rotas::Route.create!(name: 'GPS', seller_uid: 'seller_2', status: Rotas::Route::STATUS_ASSIGNED)
    route.visit_events.create!(
      event_type: Rotas::VisitEvent::EVENT_LOCATION_SAMPLE, latitude: -23.55, longitude: -46.63,
      recorded_at: Time.zone.now
    )

    assert_equal true, Rotas::RouteSerializer.render(route.reload, detailed: false)[:recorded_execution]
  end

  def test_detail_includes_new_telemetry_in_place_of_the_old_block
    telemetry = Rotas::RouteSerializer.render(preloaded_route, detailed: true)[:telemetry]

    assert_equal Rotas::TelemetryCalculator.for_route(preloaded_route), telemetry
    assert_in_delta 200.5, telemetry[:distance_discrepancy_meters], 0.001
    refute telemetry.key?(:total_visit_duration_seconds)
  end

  def test_detail_nests_attendances_with_proximity_inside_each_stop
    attendance = attend(@stop, STOP_LAT, STOP_LNG)

    stop = Rotas::RouteSerializer.render(preloaded_route, detailed: true)[:stops].first
    json = stop[:attendances].first

    assert_equal 1, stop[:attendances].size
    assert_equal attendance.id, json[:id]
    assert_equal 'visited', json[:status]
    assert_equal attendance.check_in_at.iso8601, json[:checked_in_at]
    assert_equal attendance.check_out_at.iso8601, json[:checked_out_at]
    assert_equal 1_800, json[:duration_seconds]
    assert_in_delta 0.0, json[:distance_from_customer_meters], 1.0
    assert_equal 'on_site', json[:proximity_status]
    assert_equal 'Próximo', json[:proximity_label]
  end

  def test_proximity_reflects_distance_and_missing_coordinates
    far = attend(@stop, STOP_LAT + 0.05, STOP_LNG + 0.05)
    unknown = @route.route_stops.last.stop_attendances.create!(
      check_in_at: Time.zone.parse('2026-12-08 11:00'), status: Rotas::StopAttendance::STATUS_IN_PROGRESS
    )

    stops = Rotas::RouteSerializer.render(preloaded_route, detailed: true)[:stops]

    assert_equal 'far_away', stops[0][:attendances].first[:proximity_status]
    assert_equal 'Muito distante', stops[0][:attendances].first[:proximity_label]
    assert_equal far.check_in_distance_meters, stops[0][:attendances].first[:distance_from_customer_meters]
    assert_equal 'unavailable', stops[1][:attendances].first[:proximity_status]
    assert_nil stops[1][:attendances].first[:distance_from_customer_meters]
    assert_nil stops[1][:attendances].first[:checked_out_at]
    assert_equal unknown.id, stops[1][:attendances].first[:id]
  end

  def test_detail_serializes_stop_timestamps_when_present
    @stop.update!(check_in_at: Time.zone.parse('2026-12-08 10:00'), check_out_at: Time.zone.parse('2026-12-08 10:30'))

    stop = Rotas::RouteSerializer.render(preloaded_route, detailed: true)[:stops].first

    assert_equal Time.zone.parse('2026-12-08 10:00').iso8601, stop[:check_in_at]
    assert_equal Time.zone.parse('2026-12-08 10:30').iso8601, stop[:check_out_at]
  end

  def test_detail_keeps_route_level_attendances
    attend(@stop, STOP_LAT, STOP_LNG)

    json = Rotas::RouteSerializer.render(preloaded_route, detailed: true)

    assert_equal 1, json[:attendances].size
    assert_equal @stop.id, json[:attendances].first[:route_stop_id]
  end

  def test_detailed_render_does_not_query_with_preloaded_associations
    attend(@stop, STOP_LAT, STOP_LNG)
    route = preloaded_route

    queries = count_queries { Rotas::RouteSerializer.render(route, detailed: true) }

    assert_equal 0, queries
  end

  private

  def preloaded_route
    Rotas::Route.includes(:visit_events, :stop_attendances, route_stops: :stop_attendances).find(@route.id)
  end

  def attend(stop, latitude, longitude)
    distance = Rotas::HaversineDistance.call(
      origin_lat: latitude, origin_lng: longitude, target_lat: stop.latitude, target_lng: stop.longitude
    )
    stop.stop_attendances.create!(
      check_in_at: Time.zone.parse('2026-12-08 10:00'), check_out_at: Time.zone.parse('2026-12-08 10:30'),
      status: Rotas::StopAttendance::STATUS_VISITED, check_in_distance_meters: distance
    )
  end
end
