# frozen_string_literal: true

require 'test_helper'

class Rotas::RecordAttendanceTest < Minitest::Test
  STOP_LAT = -23.55052
  STOP_LNG = -46.633308

  def setup
    @route = Rotas::Route.create!(
      name: 'Rota Teste', seller_uid: 'seller_1', status: Rotas::Route::STATUS_ASSIGNED, due_date: Date.today,
      target_completion_percent: 100, target_completed_stops: 2
    )
    @stop1 = create_stop(@route, 1, STOP_LAT, STOP_LNG)
    @stop2 = create_stop(@route, 2, -23.56052, -46.643308)
  end

  def test_check_in_creates_attendance_and_starts_route
    stop = check_in(@stop1, latitude: STOP_LAT, longitude: STOP_LNG)

    assert_equal Rotas::RouteStop::STATUS_IN_PROGRESS, stop.status
    assert_equal 1, stop.stop_attendances.size
    attendance = stop.stop_attendances.first
    assert_equal Rotas::StopAttendance::STATUS_IN_PROGRESS, attendance.status
    assert_nil attendance.check_out_at
    assert_equal attendance.check_in_at, stop.check_in_at
    assert_equal Rotas::Route::STATUS_IN_PROGRESS, @route.reload.status
  end

  def test_check_in_audits_proximity_when_on_site
    stop = check_in(@stop1, latitude: STOP_LAT, longitude: STOP_LNG)
    distance = stop.stop_attendances.first.check_in_distance_meters

    assert_in_delta 0.0, distance, 1.0
    assert_equal :on_site, Rotas::HaversineDistance.assess_proximity(distance)[:status]
    assert_in_delta 0.0, stop.check_in_distance_meters, 1.0
  end

  def test_check_in_audits_proximity_when_far_away
    stop = check_in(@stop1, latitude: STOP_LAT + 0.03, longitude: STOP_LNG + 0.03)
    distance = stop.stop_attendances.first.check_in_distance_meters

    assert_operator distance, :>, Rotas::HaversineDistance::THRESHOLD_DISTANT_METERS
    assert_equal :far_away, Rotas::HaversineDistance.assess_proximity(distance)[:status]
  end

  def test_check_in_without_coordinates_has_no_distance
    stop = check_in(@stop1)

    assert_nil stop.stop_attendances.first.check_in_distance_meters
    assert_equal :unavailable, Rotas::HaversineDistance.assess_proximity(nil)[:status]
  end

  def test_check_in_rejects_invalid_coordinates
    error = assert_raises(Rotas::AttendanceError) { check_in(@stop1, latitude: 200, longitude: 10) }

    assert_includes error.message, 'Coordenadas'
    assert_equal 0, Rotas::StopAttendance.count
  end

  def test_check_in_uses_given_time
    time = Time.zone.parse('2026-12-08 10:00:00')

    stop = check_in(@stop1, checked_in_at: time.iso8601)

    assert_equal time, stop.stop_attendances.first.check_in_at
  end

  def test_check_in_rejects_invalid_time
    assert_raises(Rotas::AttendanceError) { check_in(@stop1, checked_in_at: 'ontem') }
  end

  def test_check_in_starts_planned_route
    @route.update!(status: Rotas::Route::STATUS_PLANNED)

    check_in(@stop1)

    assert_equal Rotas::Route::STATUS_IN_PROGRESS, @route.reload.status
  end

  def test_rejects_second_open_check_in
    check_in(@stop1)

    error = assert_raises(Rotas::AttendanceError) { check_in(@stop1) }

    assert_equal 'Já existe um atendimento em andamento para esta parada.', error.message
    assert_equal 1, Rotas::StopAttendance.count
  end

  def test_check_in_locks_update_assignment
    refute @route.recorded_execution?

    check_in(@stop1)

    assert @route.reload.recorded_execution?
    assert_raises(Rotas::AuditedRouteModificationError) do
      Rotas::UpdateAssignment.call(
        route: @route, seller_uid: 'outro_vendedor', due_date: Date.today, customers: stop_customers
      )
    end
  end

  def test_check_out_calculates_duration_and_visits_stop
    check_in(@stop1, checked_in_at: '2026-12-08 10:00:00')

    stop = check_out(
      @stop1,
      outcome: 'visited', checked_out_at: '2026-12-08 10:45:00', feedback_notes: 'Ok',
      latitude: STOP_LAT, longitude: STOP_LNG
    )

    attendance = stop.stop_attendances.first
    assert_equal Rotas::RouteStop::STATUS_VISITED, stop.status
    assert_equal Rotas::StopAttendance::STATUS_VISITED, attendance.status
    assert_equal 2_700, attendance.visit_duration_seconds
    assert_equal 2_700, stop.visit_duration_seconds
    assert_equal 'Ok', stop.feedback
    assert_equal 'Ok', attendance.feedback
    assert_in_delta 0.0, attendance.check_out_distance_meters, 1.0
    assert_equal attendance.check_out_at, stop.check_out_at
  end

  def test_check_out_without_open_check_in_fails
    error = assert_raises(Rotas::AttendanceError) { check_out(@stop1, outcome: 'visited') }

    assert_equal 'Nenhum check-in em aberto encontrado para esta parada.', error.message
  end

  def test_check_out_cannot_precede_check_in
    check_in(@stop1, checked_in_at: '2026-12-08 10:00:00')

    error = assert_raises(Rotas::AttendanceError) do
      check_out(@stop1, outcome: 'visited', checked_out_at: '2026-12-08 09:00:00')
    end

    assert_includes error.message, 'anterior ao check-in'
    assert_nil @stop1.stop_attendances.first.check_out_at
  end

  def test_not_visited_requires_reason
    check_in(@stop1)

    error = assert_raises(Rotas::AttendanceError) { check_out(@stop1, outcome: 'not_visited') }

    assert_includes error.message, 'motivo'
    assert_equal Rotas::RouteStop::STATUS_IN_PROGRESS, @stop1.reload.status
  end

  def test_not_visited_with_reason
    check_in(@stop1)

    stop = check_out(@stop1, outcome: 'not_visited', non_visit_reason: 'Loja fechada')

    assert_equal Rotas::RouteStop::STATUS_NOT_VISITED, stop.status
    assert_equal 'Loja fechada', stop.not_visited_reason
    assert_equal 'Loja fechada', stop.stop_attendances.first.not_visited_reason
  end

  def test_awaiting_feedback_keeps_route_open
    check_in(@stop1)

    stop = check_out(@stop1, outcome: 'awaiting_feedback')

    assert_equal Rotas::RouteStop::STATUS_AWAITING_FEEDBACK, stop.status
    assert_equal Rotas::Route::STATUS_IN_PROGRESS, @route.reload.status
  end

  def test_check_out_rejects_invalid_outcome
    check_in(@stop1)

    assert_raises(Rotas::AttendanceError) { check_out(@stop1, outcome: 'talvez') }
    assert_raises(Rotas::AttendanceError) { check_out(@stop1, {}) }
  end

  def test_check_out_by_attendance_id
    check_in(@stop1)
    attendance = @stop1.stop_attendances.first

    stop = check_out(@stop1, outcome: 'visited', attendance_id: attendance.id)

    assert_equal Rotas::StopAttendance::STATUS_VISITED, stop.stop_attendances.first.status
  end

  def test_check_out_with_unknown_attendance_id_fails
    check_in(@stop1)

    assert_raises(Rotas::AttendanceError) { check_out(@stop1, outcome: 'visited', attendance_id: 0) }
  end

  def test_allows_new_visit_after_check_out
    check_in(@stop1, checked_in_at: '2026-12-08 10:00:00')
    check_out(@stop1, outcome: 'awaiting_feedback', checked_out_at: '2026-12-08 10:10:00')

    stop = check_in(@stop1, checked_in_at: '2026-12-08 11:00:00')

    assert_equal 2, stop.stop_attendances.size
    assert_equal Rotas::RouteStop::STATUS_IN_PROGRESS, stop.status
    assert_nil stop.check_out_at
  end

  def test_route_stays_in_progress_while_stops_are_open
    check_in(@stop1)
    check_out(@stop1, outcome: 'visited')

    assert_equal Rotas::Route::STATUS_IN_PROGRESS, @route.reload.status
  end

  def test_route_completes_when_all_stops_are_visited
    visit(@stop1, 'visited')
    visit(@stop2, 'visited')

    assert_equal Rotas::Route::STATUS_COMPLETED, @route.reload.status
  end

  def test_route_completes_when_resolved_with_at_least_one_visited
    visit(@stop1, 'visited')
    visit(@stop2, 'not_visited', non_visit_reason: 'Sem acesso')

    assert_equal Rotas::Route::STATUS_COMPLETED, @route.reload.status
  end

  def test_route_is_not_completed_when_resolved_without_any_visit
    visit(@stop1, 'not_visited', non_visit_reason: 'Loja fechada')
    visit(@stop2, 'not_visited', non_visit_reason: 'Sem acesso')

    assert_equal Rotas::Route::STATUS_NOT_COMPLETED, @route.reload.status
  end

  def test_awaiting_feedback_stop_prevents_route_conclusion
    visit(@stop1, 'visited')
    visit(@stop2, 'awaiting_feedback')

    assert_equal Rotas::Route::STATUS_IN_PROGRESS, @route.reload.status
  end

  def test_check_in_records_responsible_user_on_route
    check_in(@stop1)

    assert_equal 'seller_1', @route.reload.last_edited_by_uid
    assert_equal 'Carlos', @route.last_edited_by_name
  end

  def test_rejects_invalid_action
    error = assert_raises(Rotas::AttendanceError) do
      Rotas::RecordAttendance.call(route_id: @route.id, stop_id: @stop1.id, attendance_action: 'cancelar')
    end

    assert_equal 'Ação de atendimento inválida.', error.message
  end

  def test_route_not_found
    assert_raises(Rotas::RouteNotFoundError) do
      Rotas::RecordAttendance.call(route_id: 0, stop_id: @stop1.id, attendance_action: 'check_in')
    end
  end

  def test_stop_not_found
    assert_raises(Rotas::StopNotFoundError) do
      Rotas::RecordAttendance.call(route_id: @route.id, stop_id: 0, attendance_action: 'check_in')
    end
  end

  def test_stop_from_another_route_is_not_found
    other = Rotas::Route.create!(name: 'Outra', seller_uid: 'seller_2', status: Rotas::Route::STATUS_ASSIGNED)
    foreign_stop = create_stop(other, 1, STOP_LAT, STOP_LNG)

    assert_raises(Rotas::StopNotFoundError) do
      Rotas::RecordAttendance.call(route_id: @route.id, stop_id: foreign_stop.id, attendance_action: 'check_in')
    end
    assert_equal 0, Rotas::StopAttendance.count
  end

  private

  def create_stop(route, order, latitude, longitude)
    route.route_stops.create!(
      customer_id: "cust_#{order}", customer_name: "Cliente #{order}", latitude: latitude, longitude: longitude,
      order: order, status: Rotas::RouteStop::STATUS_PENDING
    )
  end

  def check_in(stop, payload = {})
    call(stop, 'check_in', payload)
  end

  def check_out(stop, payload = {})
    call(stop, 'check_out', payload)
  end

  def call(stop, attendance_action, payload)
    payload = payload.dup
    Rotas::RecordAttendance.call(
      route_id: stop.route_id, stop_id: stop.id, attendance_action: attendance_action,
      attendance_id: payload.delete(:attendance_id), payload: payload,
      current_user_uid: 'seller_1', current_user_name: 'Carlos'
    )
  end

  def visit(stop, outcome, **payload)
    check_in(stop)
    check_out(stop, { outcome: outcome }.merge(payload))
  end

  def stop_customers
    @route.route_stops.map do |stop|
      { customer_id: stop.customer_id, customer_name: stop.customer_name,
        latitude: stop.latitude, longitude: stop.longitude }
    end
  end
end
