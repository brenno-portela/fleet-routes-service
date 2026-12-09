# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class Rotas::UpdateAssignmentTest < Minitest::Test
  def setup
    @route_attrs = {
      name: 'Rota Teste',
      seller_uid: 'seller_123',
      seller_name: 'Carlos',
      seller_email: 'carlos@teste.com',
      status: Rotas::Route::STATUS_ASSIGNED,
      due_date: Date.today,
      target_completion_percent: 90,
      state: 'SP'
    }

    @route = Rotas::Route.create!(@route_attrs)

    @customer_1 = {
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      address: 'Rua A, 100',
      phone: '11999999999',
      email: 'clientea@teste.com'
    }

    @customer_2 = {
      customer_id: 'cust_002',
      customer_name: 'Cliente B',
      latitude: -23.56052,
      longitude: -46.643308,
      address: 'Rua B, 200',
      phone: '11988888888',
      email: 'clienteb@teste.com'
    }

    @customer_3 = {
      customer_id: 'cust_003',
      customer_name: 'Cliente C',
      latitude: -23.57052,
      longitude: -46.653308,
      address: 'Rua C, 300',
      phone: '11977777777',
      email: 'clientec@teste.com'
    }
  end

  def test_updates_administrative_details_successfully
    customers = [@customer_1, @customer_2]
    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'new_seller_456',
      seller_name: 'João',
      seller_email: 'joao@teste.com',
      due_date: Date.tomorrow,
      name: 'Rota Atualizada',
      target_completion_percent: 85,
      notes: 'Notas importantes',
      customers: customers,
      current_user_uid: 'user_123',
      current_user_name: 'Admin'
    )

    assert_equal 'Rota Atualizada', result.name
    assert_equal 'new_seller_456', result.seller_uid
    assert_equal 'João', result.seller_name
    assert_equal 'joao@teste.com', result.seller_email
    assert_equal Date.tomorrow, result.due_date
    assert_equal 85, result.target_completion_percent
    assert_equal 'Notas importantes', result.assignment_notes
    assert_equal 'user_123', result.last_edited_by_uid
    assert_equal 'Admin', result.last_edited_by_name
  end

  def test_reorders_and_updates_stops_on_unexecuted_route
    # Cria a rota com 2 paradas na ordem 1, 2
    @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )
    @route.route_stops.create!(
      customer_id: 'cust_002',
      customer_name: 'Cliente B',
      latitude: -23.56052,
      longitude: -46.643308,
      order: 2,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    # Atualiza para uma nova ordem: cust_002 primeiro, cust_003 segundo
    customers = [@customer_2, @customer_3]
    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers
    )

    stops = result.route_stops.ordered
    assert_equal 2, stops.size

    # Verifica a reordenação
    assert_equal 'cust_002', stops[0].customer_id
    assert_equal 1, stops[0].order
    assert_equal 'cust_003', stops[1].customer_id
    assert_equal 2, stops[1].order

    # Verifica que cust_001 foi deletado
    assert_nil Rotas::Route.find_by(id: @route.id)&.route_stops&.find_by(customer_id: 'cust_001')
  end

  def test_raises_audited_error_when_changing_stops_on_in_progress_route
    # Define a rota como in_progress (recorded_execution? retorna true)
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)

    # Cria uma parada
    @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    # Tenta mudar as paradas
    customers = [@customer_2, @customer_3]

    error = assert_raises(Rotas::AuditedRouteModificationError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: customers
      )
    end

    assert_includes error.message, 'check-in, feedback ou navegação'
  end

  def test_raises_audited_error_when_changing_seller_on_visited_route
    # Cria uma parada com status visited (recorded_execution? retorna true)
    @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_VISITED
    )

    # Tenta mudar o seller
    customers = [@customer_1]

    error = assert_raises(Rotas::AuditedRouteModificationError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'new_seller_xyz',
        due_date: Date.today,
        customers: customers
      )
    end

    assert_includes error.message, 'auditoria'
  end

  def test_allows_admin_edit_on_executed_route_when_stops_and_seller_unchanged
    # Define a rota como executed
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)

    # Parada com os mesmos dados que serão reenviados (dados de cliente diferentes acionariam a trava)
    @route.route_stops.create!(@customer_1.merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))

    # Atualiza apenas campos administrativos, mantendo o mesmo seller e paradas
    customers = [@customer_1]
    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123', # mesmo seller
      due_date: Date.tomorrow,
      name: 'Rota com Edição Admin',
      target_completion_percent: 75,
      customers: customers
    )

    assert_equal 'Rota com Edição Admin', result.name
    assert_equal 75, result.target_completion_percent
    assert_equal Date.tomorrow, result.due_date

    # Verifica que as paradas não foram alteradas
    assert_equal 1, result.route_stops.size
    assert_equal 'cust_001', result.route_stops.first.customer_id
  end

  def test_recalculates_target_completed_stops_on_admin_edit_of_executed_route
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)
    [@customer_1, @customer_2, @customer_3].each_with_index do |customer, idx|
      @route.route_stops.create!(customer.merge(order: idx + 1, status: Rotas::RouteStop::STATUS_PENDING))
    end

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      target_completion_percent: 50,
      customers: [@customer_1, @customer_2, @customer_3]
    )

    # 3 paradas * 50% = 1,5 -> 2
    assert_equal 2, result.target_completed_stops
  end

  def test_updates_customer_data_when_stop_list_is_unchanged
    @route.route_stops.create!(@customer_1.merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: [@customer_1.merge(address: 'Rua Corrigida, 999', latitude: -23.5)]
    )

    stop = result.route_stops.first
    assert_equal 'Rua Corrigida, 999', stop.address
    assert_in_delta(-23.5, stop.latitude.to_f, 0.000001)
  end

  def test_keeps_optional_stop_fields_when_omitted
    @route.route_stops.create!(@customer_1.merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: [@customer_1.slice(:customer_id, :customer_name, :latitude, :longitude)]
    )

    stop = result.route_stops.first
    assert_equal 'Rua A, 100', stop.address
    assert_equal '11999999999', stop.phone
  end

  def test_raises_audited_error_when_changing_customer_data_on_executed_route
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)
    @route.route_stops.create!(@customer_1.merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))

    [{ address: 'Outro endereço' }, { latitude: -23.6 }, { phone: '' }].each do |change|
      error = assert_raises(Rotas::AuditedRouteModificationError, "esperava 422 para #{change}") do
        Rotas::UpdateAssignment.call(
          route: @route,
          seller_uid: 'seller_123',
          due_date: Date.today,
          customers: [@customer_1.merge(change)]
        )
      end
      assert_includes error.message, 'auditoria'
    end

    assert_equal 'Rua A, 100', @route.route_stops.reload.first.address
  end

  def test_allows_resending_same_customer_data_with_equivalent_formats_on_executed_route
    @route.update!(status: Rotas::Route::STATUS_IN_PROGRESS)
    @route.route_stops.create!(@customer_1.except(:email).merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))

    # Coordenadas como string (formato JSON/form) e email vazio onde o banco tem nulo não contam como alteração
    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      name: 'Só o nome mudou',
      customers: [@customer_1.merge(latitude: '-23.55052', longitude: '-46.633308', email: '')]
    )

    assert_equal 'Só o nome mudou', result.name
  end

  def test_accepts_due_date_in_brazilian_format
    result = Rotas::UpdateAssignment.call(
      route: @route, seller_uid: 'seller_123', due_date: '05/03/2027', customers: [@customer_1]
    )

    assert_equal Date.new(2027, 3, 5), result.due_date
    assert_equal 'Rota 05/03/2027', result.name
  end

  def test_rejects_due_date_outside_brazilian_format_without_saving
    original_due_date = @route.due_date

    ['2027/03/05', '2027-02-31', '31/02/2027', '5/3/2027', 'abc'].each do |invalid|
      error = assert_raises(Rotas::InvalidAssignmentError, "esperava erro para #{invalid}") do
        Rotas::UpdateAssignment.call(
          route: @route, seller_uid: 'seller_123', due_date: invalid, customers: [@customer_1]
        )
      end
      assert_includes error.message, 'DD/MM/AAAA'
    end

    assert_equal original_due_date, @route.reload.due_date
  end

  def test_accepts_target_completion_percent_as_numeric_string
    result = Rotas::UpdateAssignment.call(
      route: @route, seller_uid: 'seller_123', due_date: Date.today,
      target_completion_percent: '50', customers: [@customer_1, @customer_2]
    )

    assert_equal 50, result.target_completion_percent
    assert_equal 1, result.target_completed_stops
  end

  def test_rejects_invalid_target_completion_percent
    ['abc', '80.5', 0, 150].each do |invalid|
      error = assert_raises(Rotas::InvalidAssignmentError, "esperava erro para #{invalid.inspect}") do
        Rotas::UpdateAssignment.call(
          route: @route, seller_uid: 'seller_123', due_date: Date.today,
          target_completion_percent: invalid, customers: [@customer_1]
        )
      end
      assert_includes error.message, 'entre 1 e 100'
    end
  end

  def test_raises_invalid_assignment_for_invalid_coordinates
    customers_invalid = [@customer_1.merge(latitude: 95.0)] # Latitude fora do intervalo

    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: customers_invalid
      )
    end

    assert_includes error.message, 'coordenadas válidas'
  end

  def test_raises_invalid_assignment_when_exceeding_24_customers
    customers = 25.times.map do |i|
      {
        customer_id: "cust_#{i}",
        customer_name: "Cliente #{i}",
        latitude: -23.55052 + (i * 0.01),
        longitude: -46.633308 + (i * 0.01)
      }
    end

    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: customers
      )
    end

    assert_includes error.message, '24 clientes'
  end

  def test_raises_invalid_assignment_for_duplicate_customer
    customers_dup = [@customer_1, @customer_1]

    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: customers_dup
      )
    end

    assert_includes error.message, 'duas vezes'
  end

  def test_raises_invalid_assignment_for_empty_customers
    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: []
      )
    end

    assert_includes error.message, 'pelo menos um cliente'
  end

  def test_raises_invalid_assignment_for_blank_seller_uid
    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: '',
        due_date: Date.today,
        customers: [@customer_1]
      )
    end

    assert_includes error.message, 'vendedor'
  end

  def test_raises_invalid_assignment_for_blank_due_date
    error = assert_raises(Rotas::InvalidAssignmentError) do
      Rotas::UpdateAssignment.call(
        route: @route,
        seller_uid: 'seller_123',
        due_date: nil,
        customers: [@customer_1]
      )
    end

    assert_includes error.message, 'data de vencimento'
  end

  def test_raises_route_not_found_error
    error = assert_raises(Rotas::RouteNotFoundError) do
      Rotas::UpdateAssignment.call(
        route_id: 99_999,
        seller_uid: 'seller_123',
        due_date: Date.today,
        customers: [@customer_1]
      )
    end

    assert_includes error.message, 'Rota não encontrada'
  end

  def test_rolls_back_transaction_on_unexpected_error
    @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )
    initial_name = @route.name

    # O save! da rota roda depois da sincronização de paradas: falhar ali exige rollback das paradas também
    @route.stub(:save!, ->(*) { raise 'Simulated error' }) do
      assert_raises(RuntimeError) do
        Rotas::UpdateAssignment.call(
          route: @route,
          seller_uid: 'seller_123',
          due_date: Date.today,
          name: 'Nome que não deve persistir',
          customers: [@customer_2, @customer_1]
        )
      end
    end

    stops = Rotas::RouteStop.where(route_id: @route.id).order(:order)
    assert_equal initial_name, Rotas::Route.find(@route.id).name
    assert_equal [['cust_001', 1]], stops.pluck(:customer_id, :order)
  end

  def test_swaps_order_of_existing_stops_without_unique_index_conflict
    @route.route_stops.create!(@customer_1.merge(order: 1, status: Rotas::RouteStop::STATUS_PENDING))
    @route.route_stops.create!(@customer_2.merge(order: 2, status: Rotas::RouteStop::STATUS_PENDING))
    original_ids = @route.route_stops.reload.to_h { |stop| [stop.customer_id, stop.id] }

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: [@customer_2, @customer_1]
    )

    stops = result.route_stops.ordered
    assert_equal [['cust_002', 1], ['cust_001', 2]], stops.map { |s| [s.customer_id, s.order] }
    # As paradas são as mesmas (atualizadas, não recriadas)
    assert_equal original_ids, stops.to_h { |stop| [stop.customer_id, stop.id] }
  end

  def test_uses_hash_with_string_keys_for_customers
    customers_string_keys = [
      {
        'customer_id' => 'cust_001',
        'customer_name' => 'Cliente A',
        'latitude' => -23.55052,
        'longitude' => -46.633308
      }
    ]

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers_string_keys
    )

    assert_equal 1, result.route_stops.size
    assert_equal 'cust_001', result.route_stops.first.customer_id
  end

  def test_creates_new_stops_for_added_customers
    # Cria uma parada inicial
    @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    # Atualiza com 3 clientes (mantém o primeiro e adiciona 2 novos)
    customers = [@customer_1, @customer_2, @customer_3]
    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers
    )

    assert_equal 3, result.route_stops.size
    customer_ids = result.route_stops.ordered.map(&:customer_id)
    assert_equal %w[cust_001 cust_002 cust_003], customer_ids
  end

  def test_updates_estimate_fields_when_provided
    customers = [@customer_1, @customer_2]
    estimate = {
      distance_meters: 15_000,
      duration_seconds: 1800
    }

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers,
      estimate: estimate
    )

    assert_equal 15_000, result.estimated_distance_meters
    assert_equal 1800, result.estimated_duration_seconds
  end

  def test_calculates_target_completed_stops
    customers = 10.times.map do |i|
      {
        customer_id: "cust_#{i}",
        customer_name: "Cliente #{i}",
        latitude: -23.55052 + (i * 0.01),
        longitude: -46.633308 + (i * 0.01)
      }
    end

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers,
      target_completion_percent: 80
    )

    # 10 clientes * 80% = 8 paradas
    assert_equal 8, result.target_completed_stops
  end

  def test_defaults_route_name_to_date_format
    customers = [@customer_1]

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.tomorrow,
      customers: customers,
      name: '' # força o padrão
    )

    assert_includes result.name, Date.tomorrow.strftime('%d/%m/%Y')
  end

  def test_call_class_method_delegates_to_instance
    customers = [@customer_1]

    result = Rotas::UpdateAssignment.call(
      route: @route,
      seller_uid: 'seller_123',
      due_date: Date.today,
      customers: customers
    )

    assert_equal @route.id, result.id
  end
end
