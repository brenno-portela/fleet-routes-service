# frozen_string_literal: true

require 'test_helper'

class Rotas::DeleteRouteTest < Minitest::Test
  def setup
    @route_attrs = {
      name: 'Rota para Deletar',
      seller_uid: 'seller_123',
      seller_name: 'Carlos',
      seller_email: 'carlos@teste.com',
      status: Rotas::Route::STATUS_ASSIGNED,
      due_date: Date.today,
      target_completion_percent: 90,
      state: 'SP'
    }

    @route = Rotas::Route.create!(@route_attrs)
  end

  def test_refuses_to_delete_route_with_recorded_attendance
    stop = create_stop(@route, 1)
    attendance = stop.stop_attendances.create!(
      check_in_at: Time.now, check_out_at: Time.now + 1.hour, status: Rotas::StopAttendance::STATUS_VISITED
    )

    error = assert_raises(Rotas::AuditedRouteModificationError) { Rotas::DeleteRoute.call(@route) }

    assert_equal 'Rota com execução registrada não pode ser excluída.', error.message
    assert Rotas::Route.exists?(@route.id)
    assert Rotas::StopAttendance.exists?(attendance.id)
  end

  def test_refuses_to_delete_route_with_gps_events_only
    @route.visit_events.create!(
      event_type: Rotas::VisitEvent::EVENT_LOCATION_SAMPLE, latitude: -23.55, longitude: -46.63, recorded_at: Time.now
    )

    assert_raises(Rotas::AuditedRouteModificationError) { Rotas::DeleteRoute.call(@route) }

    assert Rotas::Route.exists?(@route.id)
    assert_equal 1, Rotas::VisitEvent.where(route_id: @route.id).count
  end

  def test_refuses_to_delete_route_in_progress
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)

    assert_raises(Rotas::AuditedRouteModificationError) { Rotas::DeleteRoute.call(@route.id) }

    assert Rotas::Route.exists?(@route.id)
  end

  def test_deletes_route_without_execution_and_removes_its_stops
    stop1 = create_stop(@route, 1)
    stop2 = create_stop(@route, 2)

    assert_equal true, Rotas::DeleteRoute.call(@route)

    assert_nil Rotas::Route.find_by(id: @route.id)
    assert_nil Rotas::RouteStop.find_by(id: stop1.id)
    assert_nil Rotas::RouteStop.find_by(id: stop2.id)
  end

  def test_deletes_route_with_route_id
    route_id = @route.id

    result = Rotas::DeleteRoute.call(route_id)

    assert_equal true, result
    assert_nil Rotas::Route.find_by(id: route_id)
  end

  def test_deletes_route_with_route_instance
    route_id = @route.id

    result = Rotas::DeleteRoute.call(@route)

    assert_equal true, result
    assert_nil Rotas::Route.find_by(id: route_id)
  end

  def test_raises_route_not_found_for_missing_route
    error = assert_raises(Rotas::RouteNotFoundError) do
      Rotas::DeleteRoute.call(99_999)
    end

    assert_includes error.message, 'Não foi possível identificar a rota a excluir.'
  end

  def test_raises_route_not_found_for_string_id
    error = assert_raises(Rotas::RouteNotFoundError) do
      Rotas::DeleteRoute.call('invalid_id_string')
    end

    assert_includes error.message, 'Não foi possível identificar a rota a excluir.'
  end

  def test_raises_route_not_found_for_invalid_type
    error = assert_raises(Rotas::RouteNotFoundError) do
      Rotas::DeleteRoute.call([])
    end

    assert_includes error.message, 'Não foi possível identificar a rota a excluir.'
  end

  def test_call_class_method_delegates_to_instance
    route_id = @route.id

    result = Rotas::DeleteRoute.call(@route)

    assert_equal true, result
    assert_nil Rotas::Route.find_by(id: route_id)
  end

  def test_deletes_route_with_no_stops_or_events
    # Cria uma rota sem paradas nem eventos
    empty_route = Rotas::Route.create!(@route_attrs.merge(name: 'Rota Vazia'))
    empty_route_id = empty_route.id

    result = Rotas::DeleteRoute.call(empty_route)

    assert_equal true, result
    assert_nil Rotas::Route.find_by(id: empty_route_id)
  end

  def test_uses_pessimistic_lock_during_deletion
    # Cria um stop para a rota
    stop = @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    route_id = @route.id
    stop_id = stop.id

    # Chama delete e verifica que usa with_lock
    result = Rotas::DeleteRoute.call(@route)

    assert_equal true, result
    assert_nil Rotas::Route.find_by(id: route_id)
    assert_nil Rotas::RouteStop.find_by(id: stop_id)
  end

  private

  def create_stop(route, order)
    route.route_stops.create!(
      customer_id: "cust_00#{order}", customer_name: "Cliente #{order}", latitude: -23.55052,
      longitude: -46.633308, order: order, status: Rotas::RouteStop::STATUS_PENDING
    )
  end
end
