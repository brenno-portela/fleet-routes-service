# frozen_string_literal: true

require 'test_helper'

class Api::V1::StopAttendancesControllerTest < ActionDispatch::IntegrationTest
  STOP_LAT = -23.55052
  STOP_LNG = -46.633308

  def setup
    @route = Route.create!(
      name: 'Rota Teste', seller_uid: 'seller_1', status: Route::STATUS_ASSIGNED, due_date: Date.today,
      target_completion_percent: 100, target_completed_stops: 1
    )
    @stop = @route.route_stops.create!(
      customer_id: 'cust_1', customer_name: 'Cliente 1', latitude: STOP_LAT, longitude: STOP_LNG,
      order: 1, status: RouteStop::STATUS_PENDING
    )
  end

  def test_check_in_returns_created_with_stop_and_attendances
    post_attendance(action: 'check_in', latitude: STOP_LAT, longitude: STOP_LNG,
                    checked_in_at: '2026-12-08T10:00:00-03:00')

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal @stop.id, json['id']
    assert_equal 'in_progress', json['status']
    assert_equal 'in_progress', json['route_status']
    assert_equal 1, json['attendances'].length
    assert_equal 'in_progress', json['attendances'][0]['status']
    assert_equal 'on_site', json['attendances'][0]['proximity_status']
    assert @route.reload.recorded_execution?
  end

  def test_check_in_far_from_customer_reports_proximity
    post_attendance(action: 'check_in', latitude: STOP_LAT + 0.05, longitude: STOP_LNG + 0.05)

    assert_response :created
    assert_equal 'far_away', JSON.parse(response.body)['attendances'][0]['proximity_status']
  end

  def test_check_out_returns_created_with_visit_duration
    post_attendance(action: 'check_in', checked_in_at: '2026-12-08T10:00:00-03:00')
    post_attendance(action: 'check_out', outcome: 'visited', feedback_notes: 'Pedido fechado',
                    checked_out_at: '2026-12-08T10:30:00-03:00')

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 'visited', json['status']
    assert_equal 'completed', json['route_status']
    assert_equal 1_800, json['visit_duration_seconds']
    assert_equal 'Pedido fechado', json['feedback']
    assert_equal 1, json['attendances'].length
  end

  def test_check_out_not_visited_stores_reason
    post_attendance(action: 'check_in')
    post_attendance(action: 'check_out', outcome: 'not_visited', non_visit_reason: 'Loja fechada')

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 'not_visited', json['status']
    assert_equal 'Loja fechada', json['not_visited_reason']
  end

  def test_duplicate_check_in_returns_422
    post_attendance(action: 'check_in')
    post_attendance(action: 'check_in')

    assert_response :unprocessable_entity
    assert_equal 'Já existe um atendimento em andamento para esta parada.', JSON.parse(response.body)['error']
  end

  def test_check_out_without_check_in_returns_422
    post_attendance(action: 'check_out', outcome: 'visited')

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'Nenhum check-in em aberto'
  end

  def test_not_visited_without_reason_returns_422
    post_attendance(action: 'check_in')
    post_attendance(action: 'check_out', outcome: 'not_visited')

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'motivo'
  end

  def test_invalid_action_returns_422
    post_attendance(action: 'cancelar')

    assert_response :unprocessable_entity
    assert_equal 'Ação de atendimento inválida.', JSON.parse(response.body)['error']
  end

  def test_missing_action_returns_422
    post_attendance({})

    assert_response :unprocessable_entity
  end

  def test_invalid_coordinates_return_422
    post_attendance(action: 'check_in', latitude: 500, longitude: 10)

    assert_response :unprocessable_entity
    assert_equal 0, StopAttendance.count
  end

  def test_unknown_route_returns_404
    post "/api/v1/routes/0/stops/#{@stop.id}/attendances", params: { action: 'check_in' }, as: :json

    assert_response :not_found
    assert_not_nil JSON.parse(response.body)['error']
  end

  def test_unknown_stop_returns_404
    post "/api/v1/routes/#{@route.id}/stops/0/attendances", params: { action: 'check_in' }, as: :json

    assert_response :not_found
    assert_equal 'Parada não encontrada.', JSON.parse(response.body)['error']
  end

  def test_stop_from_another_route_returns_404
    other = Route.create!(name: 'Outra', seller_uid: 'seller_2', status: Route::STATUS_ASSIGNED)
    foreign = other.route_stops.create!(
      customer_id: 'cust_9', customer_name: 'Cliente 9', latitude: STOP_LAT, longitude: STOP_LNG, order: 1
    )

    post "/api/v1/routes/#{@route.id}/stops/#{foreign.id}/attendances", params: { action: 'check_in' }, as: :json

    assert_response :not_found
  end

  private

  def post_attendance(params)
    post "/api/v1/routes/#{@route.id}/stops/#{@stop.id}/attendances", params: params, as: :json
  end
end
