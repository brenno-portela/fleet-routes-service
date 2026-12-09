# frozen_string_literal: true

require 'test_helper'

class Rotas::TelemetryCalculatorDetailedTest < Minitest::Test
  include QueryCounter

  def setup
    @route = Rotas::Route.create!(
      name: 'Rota', seller_uid: 'seller_1', status: Rotas::Route::STATUS_IN_PROGRESS,
      estimated_distance_meters: 1_000, estimated_duration_seconds: 7_200
    )
  end

  def test_distance_variance_against_planned
    @route.update!(actual_distance_meters: 1_500.456)

    telemetry = Rotas::TelemetryCalculator.for_route(@route)

    assert_in_delta 1_000.0, telemetry[:planned_distance_meters], 0.001
    assert_in_delta 1_500.46, telemetry[:actual_distance_meters], 0.001
    assert_in_delta 500.46, telemetry[:distance_discrepancy_meters], 0.001
    assert_in_delta 50.05, telemetry[:distance_variance_percent], 0.001
    assert_equal 7_200, telemetry[:estimated_duration_seconds]
  end

  def test_variance_is_zero_when_planned_is_zero_or_missing
    @route.update!(estimated_distance_meters: 0, actual_distance_meters: 800)
    zero = Rotas::TelemetryCalculator.for_route(@route)

    @route.update!(estimated_distance_meters: nil)
    missing = Rotas::TelemetryCalculator.for_route(@route)

    assert_in_delta 0.0, zero[:distance_variance_percent], 0.0
    assert_in_delta 800.0, zero[:distance_discrepancy_meters], 0.001
    assert_in_delta 0.0, missing[:distance_variance_percent], 0.0
    assert_in_delta 0.0, missing[:planned_distance_meters], 0.0
  end

  def test_negative_discrepancy_when_actual_is_shorter
    @route.update!(actual_distance_meters: 400)

    telemetry = Rotas::TelemetryCalculator.for_route(@route)

    assert_in_delta(-600.0, telemetry[:distance_discrepancy_meters], 0.001)
    assert_in_delta(-60.0, telemetry[:distance_variance_percent], 0.001)
  end

  def test_everything_is_zero_without_events_and_attendances
    @route.update!(estimated_distance_meters: nil)

    telemetry = Rotas::TelemetryCalculator.for_route(@route)

    assert_equal 0.0, telemetry[:actual_distance_meters]
    assert_equal 0, telemetry[:total_attendance_duration_seconds]
    assert_equal 0, telemetry[:total_route_duration_seconds]
    assert_equal 0, telemetry[:transit_duration_seconds]
    assert_equal 0, telemetry[:gps_samples_count]
    assert_equal 0.0, telemetry[:feedback_coverage_percent]
  end

  def test_transit_is_route_time_minus_attendance_time_using_gps_events
    gps_event('2026-12-08 12:00:00', -23.56) # fora de ordem de propósito
    gps_event('2026-12-08 10:00:00', -23.55)
    stop1 = create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    stop2 = create_stop(2, Rotas::RouteStop::STATUS_NOT_VISITED)
    stop3 = create_stop(3, Rotas::RouteStop::STATUS_AWAITING_FEEDBACK)
    attend(stop1, '10:10', '10:40', Rotas::StopAttendance::STATUS_VISITED)           # 1800
    attend(stop2, '11:00', '11:15', Rotas::StopAttendance::STATUS_NOT_VISITED)       # 900
    attend(stop3, '11:30', '11:40', Rotas::StopAttendance::STATUS_AWAITING_FEEDBACK) # 600: não conta

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_equal 7_200, telemetry[:total_route_duration_seconds]
    assert_equal 2_700, telemetry[:total_attendance_duration_seconds]
    assert_equal 4_500, telemetry[:transit_duration_seconds]
    assert_equal 2, telemetry[:gps_samples_count]
  end

  def test_falls_back_to_attendance_window_without_gps_events
    stop1 = create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    stop2 = create_stop(2, Rotas::RouteStop::STATUS_VISITED)
    attend(stop1, '10:00', '10:30', Rotas::StopAttendance::STATUS_VISITED) # 1800
    attend(stop2, '11:00', '11:20', Rotas::StopAttendance::STATUS_VISITED) # 1200

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_equal 4_800, telemetry[:total_route_duration_seconds]
    assert_equal 3_000, telemetry[:total_attendance_duration_seconds]
    assert_equal 1_800, telemetry[:transit_duration_seconds]
  end

  def test_single_gps_event_also_uses_the_fallback
    gps_event('2026-12-08 09:00:00', -23.55)
    stop = create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    attend(stop, '10:00', '10:30', Rotas::StopAttendance::STATUS_VISITED)

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_equal 1_800, telemetry[:total_route_duration_seconds]
    assert_equal 1, telemetry[:gps_samples_count]
  end

  def test_open_attendance_is_ignored_by_the_fallback
    stop = create_stop(1, Rotas::RouteStop::STATUS_IN_PROGRESS)
    stop.stop_attendances.create!(check_in_at: Time.zone.parse('2026-12-08 10:00'), status: 'in_progress')

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_equal 0, telemetry[:total_route_duration_seconds]
    assert_equal 0, telemetry[:total_attendance_duration_seconds]
  end

  def test_transit_never_goes_below_zero
    gps_event('2026-12-08 10:00:00', -23.55)
    gps_event('2026-12-08 10:10:00', -23.56)
    stop = create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    attend(stop, '10:00', '10:30', Rotas::StopAttendance::STATUS_VISITED)

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_equal 600, telemetry[:total_route_duration_seconds]
    assert_equal 1_800, telemetry[:total_attendance_duration_seconds]
    assert_equal 0, telemetry[:transit_duration_seconds]
  end

  def test_feedback_coverage_counts_visited_and_not_visited_stops
    create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    create_stop(2, Rotas::RouteStop::STATUS_NOT_VISITED)
    create_stop(3, Rotas::RouteStop::STATUS_PENDING)

    telemetry = Rotas::TelemetryCalculator.for_route(reload_route)

    assert_in_delta 66.67, telemetry[:feedback_coverage_percent], 0.001
  end

  def test_does_not_query_when_associations_are_preloaded
    gps_event('2026-12-08 10:00:00', -23.55)
    gps_event('2026-12-08 11:00:00', -23.56)
    stop = create_stop(1, Rotas::RouteStop::STATUS_VISITED)
    attend(stop, '10:10', '10:40', Rotas::StopAttendance::STATUS_VISITED)
    route = reload_route

    queries = count_queries { Rotas::TelemetryCalculator.for_route(route) }

    assert_equal 0, queries
  end

  private

  def reload_route
    Rotas::Route.includes(:visit_events, route_stops: :stop_attendances).find(@route.id)
  end

  def gps_event(time, latitude)
    @route.visit_events.create!(
      event_type: Rotas::VisitEvent::EVENT_LOCATION_SAMPLE, latitude: latitude, longitude: -46.63,
      recorded_at: Time.zone.parse(time)
    )
  end

  def create_stop(order, status)
    @route.route_stops.create!(
      customer_id: "cust_#{order}", customer_name: "Cliente #{order}", latitude: -23.55, longitude: -46.63,
      order: order, status: status
    )
  end

  def attend(stop, check_in, check_out, status)
    stop.stop_attendances.create!(
      check_in_at: Time.zone.parse("2026-12-08 #{check_in}"), check_out_at: Time.zone.parse("2026-12-08 #{check_out}"),
      status: status
    )
  end
end
