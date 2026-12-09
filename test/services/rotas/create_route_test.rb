# frozen_string_literal: true

require 'test_helper'

class Rotas::CreateRouteTest < Minitest::Test
  def setup
    @customers = [customer(1), customer(2), customer(3)]
  end

  def test_creates_route_with_ordered_pending_stops
    route = Rotas::CreateRoute.call(
      seller_uid: 'seller_1', seller_name: 'Carlos', seller_email: 'carlos@teste.com',
      due_date: '15/12/2026', customers: @customers, name: 'Rota Zona Sul', notes: 'Levar catálogo',
      current_user_uid: 'admin_1', current_user_name: 'Admin'
    )

    assert route.persisted?
    assert_equal 'Rota Zona Sul', route.name
    assert_equal Rotas::Route::STATUS_ASSIGNED, route.status
    assert_equal 'seller_1', route.seller_uid
    assert_equal Date.new(2026, 12, 15), route.due_date
    assert_equal 'admin_1', route.created_by_uid
    assert_equal 'Admin', route.created_by_name
    assert_equal 'Levar catálogo', route.assignment_notes
    assert_equal %w[cust_1 cust_2 cust_3], route.route_stops.map(&:customer_id)
    assert_equal [1, 2, 3], route.route_stops.map(&:order)
    assert(route.route_stops.all? { |stop| stop.status == Rotas::RouteStop::STATUS_PENDING })
    refute route.recorded_execution?
  end

  def test_new_route_is_not_audit_locked_and_can_be_updated
    route = Rotas::CreateRoute.call(seller_uid: 'seller_1', due_date: '15/12/2026', customers: @customers)

    updated = Rotas::UpdateAssignment.call(
      route: route, seller_uid: 'seller_2', due_date: '16/12/2026', customers: [@customers.first]
    )

    assert_equal 'seller_2', updated.seller_uid
    assert_equal 1, updated.route_stops.size
  end

  def test_calculates_target_completed_stops_rounding_up
    route = Rotas::CreateRoute.call(
      seller_uid: 'seller_1', due_date: '15/12/2026', customers: @customers, target_completion_percent: 50
    )

    assert_equal 50, route.target_completion_percent
    assert_equal 2, route.target_completed_stops
  end

  def test_defaults_target_percent_to_90
    route = Rotas::CreateRoute.call(seller_uid: 'seller_1', due_date: '15/12/2026', customers: @customers)

    assert_equal 90, route.target_completion_percent
    assert_equal 3, route.target_completed_stops
  end

  def test_defaults_name_from_due_date
    route = Rotas::CreateRoute.call(seller_uid: 'seller_1', due_date: '15/12/2026', customers: @customers)

    assert_equal 'Rota 15/12/2026', route.name
  end

  def test_route_type_defaults_to_shared_and_accepts_seller_planned
    shared = Rotas::CreateRoute.call(seller_uid: 's', due_date: '15/12/2026', customers: @customers)
    planned = Rotas::CreateRoute.call(
      seller_uid: 's', due_date: '15/12/2026', customers: @customers, route_type: 'seller_planned'
    )

    assert_equal 'shared', shared.assignment_type
    assert_equal 'seller_planned', planned.assignment_type
  end

  def test_rejects_unknown_route_type
    assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::CreateRoute.call(seller_uid: 's', due_date: '15/12/2026', customers: @customers, route_type: 'x')
    end
  end

  def test_stores_estimate_and_external_id
    route = Rotas::CreateRoute.call(
      seller_uid: 's', due_date: '15/12/2026', customers: @customers, external_id: 'EXT-1',
      estimate: { distance_meters: 12_500.5, duration_seconds: 3_600 }
    )

    assert_equal 'EXT-1', route.external_id
    assert_in_delta 12_500.5, route.estimated_distance_meters, 0.01
    assert_equal 3_600, route.estimated_duration_seconds
  end

  def test_accepts_customers_with_string_keys
    customers = @customers.map { |customer| customer.transform_keys(&:to_s) }

    route = Rotas::CreateRoute.call(seller_uid: 's', due_date: '15/12/2026', customers: customers)

    assert_equal 3, route.route_stops.size
  end

  def test_rejects_missing_seller
    assert_invalid('Informe o vendedor') { create(seller_uid: ' ') }
    assert_invalid('Informe o vendedor') { create(seller_uid: nil) }
  end

  def test_rejects_blank_or_invalid_due_date
    assert_invalid('Informe a data de vencimento') { create(due_date: nil) }
    assert_invalid('Data de vencimento inválida') { create(due_date: '2026/12/15') }
    assert_invalid('Data de vencimento inválida') { create(due_date: '31/02/2026') }
  end

  def test_rejects_empty_customers
    assert_invalid('Selecione pelo menos um cliente') { create(customers: []) }
    assert_invalid('Selecione pelo menos um cliente') { create(customers: nil) }
  end

  def test_rejects_more_than_24_customers
    customers = (1..25).map { |index| customer(index) }

    assert_invalid('no máximo 24') { create(customers: customers) }
  end

  def test_accepts_exactly_24_customers
    route = create(customers: (1..24).map { |index| customer(index) })

    assert_equal 24, route.route_stops.size
  end

  def test_rejects_duplicate_customers
    assert_invalid('duas vezes') { create(customers: [customer(1), customer(1)]) }
  end

  def test_rejects_invalid_coordinates
    assert_invalid('coordenadas válidas') { create(customers: [customer(1).merge(latitude: 200)]) }
    assert_invalid('coordenadas válidas') { create(customers: [customer(1).merge(latitude: nil)]) }
    assert_invalid('coordenadas válidas') { create(customers: [customer(1).merge(latitude: 0, longitude: 0)]) }
  end

  def test_rejects_invalid_target_percent
    assert_invalid('meta de conclusão') { create(target_completion_percent: 0) }
    assert_invalid('meta de conclusão') { create(target_completion_percent: 101) }
  end

  def test_failures_do_not_persist_anything
    assert_invalid('Selecione') { create(customers: []) }

    assert_equal 0, Rotas::Route.count
    assert_equal 0, Rotas::RouteStop.count
  end

  def test_rolls_back_route_when_a_stop_is_invalid
    broken = customer(2).merge(customer_name: nil)

    assert_raises(ActiveRecord::RecordInvalid) { create(customers: [customer(1), broken]) }

    assert_equal 0, Rotas::Route.count
    assert_equal 0, Rotas::RouteStop.count
  end

  def test_instance_entry_point
    route = Rotas::CreateRoute.new.call(seller_uid: 's', due_date: '15/12/2026', customers: @customers)

    assert route.persisted?
  end

  private

  def create(**overrides)
    defaults = { seller_uid: 'seller_1', due_date: '15/12/2026', customers: @customers }

    Rotas::CreateRoute.call(**defaults, **overrides)
  end

  def assert_invalid(message_part, &)
    error = assert_raises(Rotas::InvalidAssignmentError, &)
    assert_includes error.message, message_part
  end

  def customer(index)
    {
      customer_id: "cust_#{index}", customer_name: "Cliente #{index}",
      latitude: -23.55 - (index * 0.001), longitude: -46.63 - (index * 0.001),
      address: "Rua #{index}, 100", phone: '11999999999', email: "c#{index}@teste.com"
    }
  end
end
