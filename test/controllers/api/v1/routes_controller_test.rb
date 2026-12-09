# frozen_string_literal: true

require 'test_helper'

class Api::V1::RoutesControllerTest < ActionDispatch::IntegrationTest
  include QueryCounter

  def setup
    @base_date = Date.today

    @route_1 = Rotas::Route.create!(
      name: 'Rota Centro',
      seller_uid: 'seller_001',
      seller_name: 'João Silva',
      seller_email: 'joao@teste.com',
      status: Rotas::Route::STATUS_ASSIGNED,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'SP'
    )

    @route_2 = Rotas::Route.create!(
      name: 'Rota Litoral',
      seller_uid: 'seller_002',
      seller_name: 'Maria Santos',
      seller_email: 'maria@teste.com',
      status: Rotas::Route::STATUS_IN_PROGRESS,
      due_date: @base_date - 1.day,
      target_completion_percent: 85,
      state: 'RJ'
    )

    @stop_1 = @route_1.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_VISITED
    )

    @stop_2 = @route_1.route_stops.create!(
      customer_id: 'cust_002',
      customer_name: 'Cliente B',
      latitude: -23.56052,
      longitude: -46.643308,
      order: 2,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    @attendance_1 = @stop_1.stop_attendances.create!(
      check_in_at: Time.now - 2.hours,
      check_out_at: Time.now - 1.hour,
      status: Rotas::StopAttendance::STATUS_VISITED
    )
  end

  def test_index_lists_routes_with_filters
    # Teste sem filtros
    get '/api/v1/routes'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 2, json.length

    # Filtro por status
    get '/api/v1/routes?status=assigned'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
    assert_equal 'Rota Centro', json[0]['name']

    # Filtro por seller
    get '/api/v1/routes?seller_uid=seller_002'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
    assert_equal 'Rota Litoral', json[0]['name']

    # Filtro por estado
    get '/api/v1/routes?state=SP'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
    assert_equal 'SP', json[0]['state']
  end

  def test_show_returns_route_with_stops_and_telemetry
    get "/api/v1/routes/#{@route_1.id}"
    assert_response :ok
    json = JSON.parse(response.body)

    assert_equal @route_1.id, json['id']
    assert_equal 'Rota Centro', json['name']
    assert_equal 'João Silva', json['seller_name']

    # Verifica presença de stops
    assert_not_empty json['stops']
    assert_equal 2, json['stops'].length
    assert_equal 'cust_001', json['stops'][0]['customer_id']

    # Verifica presença de attendances
    assert_not_empty json['attendances']

    # Verifica presença de telemetry
    assert_not_nil json['telemetry']
    assert json['telemetry'].key?('total_attendance_duration_seconds')
  end

  def test_show_returns_404_for_non_existent_route
    get '/api/v1/routes/99999'
    assert_response :not_found
    json = JSON.parse(response.body)
    assert_not_nil json['error']
  end

  def test_update_modifies_route_successfully
    # @stop_1 já foi visitada (trava de auditoria ativa):
    # mesmas paradas e vendedor permitem só edição administrativa
    update_params = {
      route: {
        name: 'Rota Centro Atualizada',
        seller_uid: 'seller_001',
        due_date: (@base_date + 1.day).strftime('%d/%m/%Y'),
        target_completion_percent: 80,
        customers: [
          { customer_id: 'cust_001', customer_name: 'Cliente A', latitude: -23.55052, longitude: -46.633308 },
          { customer_id: 'cust_002', customer_name: 'Cliente B', latitude: -23.56052, longitude: -46.643308 }
        ]
      }
    }

    patch "/api/v1/routes/#{@route_1.id}", params: update_params, as: :json,
          headers: { 'X-User-UID' => 'user_123', 'X-User-Name' => 'Admin' }

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 'Rota Centro Atualizada', json['name']
    assert_equal 80, json['target_completion_percent']
    assert_equal (@base_date + 1.day).strftime('%d/%m/%Y'), json['due_date']
  end

  def test_update_applies_estimate_and_defaults_target_when_omitted
    route = Rotas::Route.create!(
      name: 'Rota Nova',
      seller_uid: 'seller_003',
      status: Rotas::Route::STATUS_ASSIGNED,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'MG'
    )

    patch "/api/v1/routes/#{route.id}", as: :json, params: {
      route: {
        seller_uid: 'seller_003',
        due_date: @base_date.strftime('%d/%m/%Y'),
        customers: [{ customer_id: 'cust_100', customer_name: 'Cliente X', latitude: -19.9167, longitude: -43.9345 }],
        estimate: { distance_meters: 12_500, duration_seconds: 2_700 }
      }
    }

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 12_500.0, json['estimated_distance_meters']
    assert_equal 2_700, json['estimated_duration_seconds']
    assert_equal 90, json['target_completion_percent']
  end

  def test_update_returns_403_or_422_when_audit_lock_triggered
    # Marca a rota como visitada (ativa audit lock)
    @route_1.update!(status: Rotas::Route::STATUS_IN_PROGRESS)
    @stop_1.update!(status: Rotas::RouteStop::STATUS_VISITED)

    # Tenta atualizar paradas (deve falhar por audit lock)
    update_params = {
      route: {
        seller_uid: 'seller_001',
        due_date: @base_date.strftime('%d/%m/%Y'),
        customers: [
          {
            customer_id: 'cust_999',
            customer_name: 'Cliente Novo',
            latitude: -23.55052,
            longitude: -46.633308
          }
        ]
      }
    }

    patch "/api/v1/routes/#{@route_1.id}", params: update_params, as: :json

    # Deve retornar 422 (unprocessable_entity)
    assert_response :unprocessable_entity
    json = JSON.parse(response.body)
    assert_not_nil json['error']
    assert_includes json['error'].downcase, 'auditoria'
  end

  def test_update_returns_422_when_changing_customer_address_on_audited_route
    patch "/api/v1/routes/#{@route_1.id}", as: :json, params: {
      route: {
        seller_uid: 'seller_001',
        due_date: @base_date.strftime('%d/%m/%Y'),
        customers: [
          { customer_id: 'cust_001', customer_name: 'Cliente A', latitude: -23.55052, longitude: -46.633308,
            address: 'Endereço novo' },
          { customer_id: 'cust_002', customer_name: 'Cliente B', latitude: -23.56052, longitude: -46.643308 }
        ]
      }
    }

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'auditoria'
    assert_nil @stop_1.reload.address
  end

  def test_destroy_removes_route_without_execution_and_its_stops
    route = Rotas::Route.create!(name: 'Rota sem execução', seller_uid: 'seller_003', status: Rotas::Route::STATUS_ASSIGNED)
    stop = route.route_stops.create!(
      customer_id: 'cust_900', customer_name: 'Cliente X', latitude: -23.5, longitude: -46.6, order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    delete "/api/v1/routes/#{route.id}", as: :json

    assert_response :ok
    assert_equal true, JSON.parse(response.body)['success']
    assert_nil Rotas::Route.find_by(id: route.id)
    assert_nil Rotas::RouteStop.find_by(id: stop.id)
  end

  def test_destroy_refuses_route_with_recorded_execution
    delete "/api/v1/routes/#{@route_1.id}", as: :json

    assert_response :unprocessable_entity
    assert_equal 'Rota com execução registrada não pode ser excluída.', JSON.parse(response.body)['error']
    assert Rotas::Route.exists?(@route_1.id)
    assert Rotas::RouteStop.exists?(@stop_1.id)
  end

  def test_destroy_returns_404_for_unknown_route
    delete '/api/v1/routes/99999', as: :json

    assert_response :not_found
  end

  def test_index_filters_by_date_range
    new_route = Rotas::Route.create!(
      name: 'Rota Futura',
      seller_uid: 'seller_001',
      status: Rotas::Route::STATUS_PLANNED,
      due_date: @base_date + 5.days,
      target_completion_percent: 90,
      state: 'SP'
    )

    get "/api/v1/routes?date_from=#{@base_date.strftime('%d/%m/%Y')}&date_to=#{@base_date.strftime('%d/%m/%Y')}"
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
    assert_equal @route_1.id, json[0]['id']
  end

  def test_index_returns_400_for_invalid_date
    get '/api/v1/routes?date_from=31-31-2026'

    assert_response :bad_request
    assert_includes JSON.parse(response.body)['error'], 'Data inválida'
  end

  # PR 9: AAAA-MM-DD (o <input type="date"> das telas) passou a ser aceito; outros formatos seguem recusados
  def test_index_accepts_iso_date_filter
    get "/api/v1/routes?date_from=#{@base_date.iso8601}"

    assert_response :ok
  end

  def test_index_rejects_unknown_date_format
    get "/api/v1/routes?date_from=#{@base_date.strftime('%Y/%m/%d')}"

    assert_response :bad_request
    assert_includes JSON.parse(response.body)['error'], 'DD/MM/AAAA'
  end

  def test_update_rejects_unknown_due_date_format_with_422
    patch "/api/v1/routes/#{@route_1.id}", as: :json, params: {
      route: { seller_uid: 'seller_001', due_date: '2026/12/01', customers: [
        { customer_id: 'cust_001', customer_name: 'Cliente A', latitude: -23.55052, longitude: -46.633308 },
        { customer_id: 'cust_002', customer_name: 'Cliente B', latitude: -23.56052, longitude: -46.643308 }
      ] }
    }

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'DD/MM/AAAA'
    assert_equal @base_date, @route_1.reload.due_date
  end

  def test_index_filters_by_search
    get '/api/v1/routes?search=Centro'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
    assert_equal 'Rota Centro', json[0]['name']
  end

  def test_index_respects_limit_parameter
    get '/api/v1/routes?limit=1'
    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 1, json.length
  end

  def test_index_includes_completion_metrics
    get '/api/v1/routes'
    assert_response :ok
    json = JSON.parse(response.body)

    route_json = json.find { |r| r['id'] == @route_1.id }
    assert_not_nil route_json
    assert_not_nil route_json['stops_count']
    assert_not_nil route_json['visited_stops_count']
    assert_not_nil route_json['completion_percent']
  end

  def test_show_includes_iso8601_timestamps
    get "/api/v1/routes/#{@route_1.id}"
    assert_response :ok
    json = JSON.parse(response.body)

    # Verifica formato ISO8601
    assert_match /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/, json['created_at']
    assert_match /\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}/, json['updated_at']
  end

  def test_update_with_invalid_assignment_returns_422
    update_params = {
      route: {
        seller_uid: 'seller_001',
        due_date: @base_date.strftime('%d/%m/%Y'),
        customers: [] # Vazio é inválido
      }
    }

    patch "/api/v1/routes/#{@route_1.id}", params: update_params, as: :json

    assert_response :unprocessable_entity
    json = JSON.parse(response.body)
    assert_not_nil json['error']
  end

  def test_update_with_missing_route_parameter_returns_400
    patch "/api/v1/routes/#{@route_1.id}", params: {}, as: :json

    assert_response :bad_request
    json = JSON.parse(response.body)
    assert_not_nil json['error']
  end

  def test_create_builds_route_with_stops
    post '/api/v1/routes', params: create_params, as: :json,
         headers: { 'X-User-UID' => 'admin_1', 'X-User-Name' => 'Admin' }

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 'Rota Nova', json['name']
    assert_equal 'assigned', json['status']
    assert_equal 'seller_009', json['seller_uid']
    assert_equal '20/12/2026', json['due_date']
    assert_equal 80, json['target_completion_percent']
    assert_equal 2, json['target_completed_stops']
    assert_in_delta 9_000.0, json['estimated_distance_meters'], 0.01
    assert_equal %w[cust_101 cust_102], json['stops'].map { |stop| stop['customer_id'] }
    assert_equal [1, 2], json['stops'].map { |stop| stop['order'] }
    assert_equal %w[pending pending], json['stops'].map { |stop| stop['status'] }

    created = Rotas::Route.find(json['id'])
    assert_equal 'admin_1', created.created_by_uid
    assert_equal 'Admin', created.created_by_name
    assert_equal 'seller_planned', created.assignment_type
  end

  def test_create_defaults_name_and_target_percent
    params = create_params
    params[:route].delete(:name)
    params[:route].delete(:target_completion_percent)

    post '/api/v1/routes', params: params, as: :json

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 'Rota 20/12/2026', json['name']
    assert_equal 90, json['target_completion_percent']
  end

  def test_create_with_empty_customers_returns_422
    params = create_params
    params[:route][:customers] = []

    assert_no_difference 'Rotas::Route.count' do
      post '/api/v1/routes', params: params, as: :json
    end

    assert_response :unprocessable_entity
    assert_not_nil JSON.parse(response.body)['error']
  end

  def test_create_with_invalid_date_returns_422
    params = create_params
    params[:route][:due_date] = '2026/12/20'

    post '/api/v1/routes', params: params, as: :json

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'DD/MM/AAAA'
  end

  def test_create_with_duplicate_customers_returns_422
    params = create_params
    params[:route][:customers] = [params[:route][:customers].first, params[:route][:customers].first]

    post '/api/v1/routes', params: params, as: :json

    assert_response :unprocessable_entity
  end

  def test_create_without_seller_returns_422
    params = create_params
    params[:route].delete(:seller_uid)

    post '/api/v1/routes', params: params, as: :json

    assert_response :unprocessable_entity
  end

  def test_create_with_invalid_stop_data_returns_422_and_persists_nothing
    params = create_params
    params[:route][:customers][1][:customer_name] = ''

    assert_no_difference ['Rotas::Route.count', 'Rotas::RouteStop.count'] do
      post '/api/v1/routes', params: params, as: :json
    end

    assert_response :unprocessable_entity
  end

  def test_create_with_missing_route_parameter_returns_400
    post '/api/v1/routes', params: {}, as: :json

    assert_response :bad_request
  end

  def test_show_includes_stops_ordered_by_order
    get "/api/v1/routes/#{@route_1.id}"
    assert_response :ok
    json = JSON.parse(response.body)

    stops = json['stops']
    assert_equal 2, stops.length
    assert_equal 1, stops[0]['order']
    assert_equal 2, stops[1]['order']
  end

  def test_show_returns_real_telemetry_and_proximity_per_stop
    @route_1.update!(estimated_distance_meters: 1_000, actual_distance_meters: 1_250)
    @attendance_1.update!(check_in_distance_meters: 40.0)

    get "/api/v1/routes/#{@route_1.id}"

    assert_response :ok
    json = JSON.parse(response.body)
    telemetry = json['telemetry']
    %w[planned_distance_meters actual_distance_meters distance_discrepancy_meters distance_variance_percent
       estimated_duration_seconds total_attendance_duration_seconds total_route_duration_seconds
       transit_duration_seconds gps_samples_count feedback_coverage_percent].each do |key|
      assert telemetry.key?(key), "telemetria sem #{key}"
    end
    assert_in_delta 250.0, telemetry['distance_discrepancy_meters'], 0.001
    assert_in_delta 25.0, telemetry['distance_variance_percent'], 0.001
    assert_equal true, json['recorded_execution']

    attendance = json['stops'][0]['attendances'][0]
    assert_equal 'on_site', attendance['proximity_status']
    assert_equal 'Próximo', attendance['proximity_label']
    assert_in_delta 40.0, attendance['distance_from_customer_meters'], 0.001
    assert_not_nil attendance['checked_in_at']
    assert_not_nil attendance['duration_seconds']
    assert_empty json['stops'][1]['attendances']
    assert_not_empty json['attendances']
  end

  def test_index_includes_actual_distance_and_execution_flag
    @route_1.update!(actual_distance_meters: 321.5)

    get '/api/v1/routes'

    json = JSON.parse(response.body).find { |route| route['id'] == @route_1.id }
    assert_in_delta 321.5, json['actual_distance_meters'], 0.001
    assert_equal true, json['recorded_execution']
    assert_equal 2, json['stops_count']
  end

  def test_index_query_count_does_not_grow_with_the_number_of_routes
    Rotas::Route.destroy_all
    build_route_with_activity(1)
    one_route = queries_for { get '/api/v1/routes' }
    assert_response :ok

    (2..5).each { |index| build_route_with_activity(index) }
    five_routes = queries_for { get '/api/v1/routes' }
    assert_response :ok

    assert_equal 5, JSON.parse(response.body).length
    assert_equal one_route, five_routes
  end

  def test_show_query_count_does_not_grow_with_the_number_of_stops
    route = build_route_with_activity(1, stops: 1)
    one_stop = queries_for { get "/api/v1/routes/#{route.id}" }
    assert_response :ok

    route = build_route_with_activity(2, stops: 5)
    five_stops = queries_for { get "/api/v1/routes/#{route.id}" }
    assert_response :ok

    assert_equal 5, JSON.parse(response.body)['stops'].length
    assert_equal one_stop, five_stops
  end

  private

  def queries_for(&)
    count_queries(&)
  end

  def build_route_with_activity(index, stops: 2)
    route = Rotas::Route.create!(name: "Rota #{index}", seller_uid: "seller_#{index}", status: Rotas::Route::STATUS_IN_PROGRESS)
    stops.times do |position|
      stop = route.route_stops.create!(
        customer_id: "c_#{index}_#{position}", customer_name: "Cliente #{position}", latitude: -23.55,
        longitude: -46.63, order: position + 1, status: Rotas::RouteStop::STATUS_VISITED
      )
      stop.stop_attendances.create!(
        check_in_at: Time.now - 2.hours, check_out_at: Time.now - 1.hour, status: Rotas::StopAttendance::STATUS_VISITED
      )
    end
    route.visit_events.create!(
      event_type: Rotas::VisitEvent::EVENT_LOCATION_SAMPLE, latitude: -23.55, longitude: -46.63, recorded_at: Time.now
    )
    route
  end

  def create_params
    {
      route: {
        name: 'Rota Nova', seller_uid: 'seller_009', seller_name: 'Ana', seller_email: 'ana@teste.com',
        due_date: '20/12/2026', target_completion_percent: 80, notes: 'Prioridade alta',
        route_type: 'seller_planned', external_id: 'EXT-77',
        estimate: { distance_meters: 9_000, duration_seconds: 5_400 },
        customers: [
          { customer_id: 'cust_101', customer_name: 'Cliente 101', latitude: -23.55, longitude: -46.63,
            address: 'Rua 1', phone: '11911111111', email: 'c101@teste.com' },
          { customer_id: 'cust_102', customer_name: 'Cliente 102', latitude: -23.56, longitude: -46.64 }
        ]
      }
    }
  end
end
