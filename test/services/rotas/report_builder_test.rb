# frozen_string_literal: true

require 'test_helper'

class Rotas::ReportBuilderTest < Minitest::Test
  def setup
    @base_date = Date.today

    # Cria rotas com diferentes status
    @route_completed = Rotas::Route.create!(
      name: 'Rota Concluída',
      seller_uid: 'seller_001',
      seller_name: 'João Silva',
      seller_email: 'joao@teste.com',
      status: Rotas::Route::STATUS_COMPLETED,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'SP',
      estimated_distance_meters: 50_000
    )

    @route_in_progress = Rotas::Route.create!(
      name: 'Rota em Andamento',
      seller_uid: 'seller_002',
      seller_name: 'Maria Santos',
      seller_email: 'maria@teste.com',
      status: Rotas::Route::STATUS_IN_PROGRESS,
      due_date: @base_date - 1.day,
      target_completion_percent: 90,
      state: 'RJ',
      estimated_distance_meters: 30_000
    )

    @route_planned = Rotas::Route.create!(
      name: 'Rota Planejada',
      seller_uid: 'seller_001',
      seller_name: 'João Silva',
      status: Rotas::Route::STATUS_PLANNED,
      due_date: @base_date + 1.day,
      target_completion_percent: 80,
      state: 'SP',
      estimated_distance_meters: 20_000
    )

    # Adiciona paradas à rota concluída
    @stop_visited = @route_completed.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_VISITED
    )

    @stop_not_visited = @route_completed.route_stops.create!(
      customer_id: 'cust_002',
      customer_name: 'Cliente B',
      latitude: -23.56052,
      longitude: -46.643308,
      order: 2,
      status: Rotas::RouteStop::STATUS_NOT_VISITED
    )

    # Adiciona paradas à rota em andamento
    @stop_pending = @route_in_progress.route_stops.create!(
      customer_id: 'cust_003',
      customer_name: 'Cliente C',
      latitude: -23.57052,
      longitude: -46.653308,
      order: 1,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    # Adiciona frequências de visitação (stop_attendances)
    @attendance_completed = @stop_visited.stop_attendances.create!(
      check_in_at: Time.now - 2.hours,
      check_out_at: Time.now - 1.hour,
      status: Rotas::StopAttendance::STATUS_VISITED
    )

    @attendance_not_visited = @stop_not_visited.stop_attendances.create!(
      check_in_at: Time.now,
      status: Rotas::StopAttendance::STATUS_NOT_VISITED
    )
  end

  def test_aggregates_summary_kpis_correctly
    report = Rotas::ReportBuilder.call

    summary = report[:summary]

    # Verifica contagens
    assert_equal 3, summary[:total_routes]
    assert_equal 1, summary[:completed_routes]

    # Verifica taxa de conclusão: 1 de 3 = 33.33%
    assert_in_delta 33.33, summary[:completion_rate_percent], 0.01

    # Verifica paradas
    assert_equal 3, summary[:total_stops]
    assert_equal 1, summary[:visited_stops]

    # Verifica cobertura de feedback: 2 paradas reportadas de 3 = 66.67%
    assert_in_delta 66.67, summary[:feedback_coverage_percent], 0.01

    # Verifica distância planejada
    total_planned = 50_000 + 30_000 + 20_000
    assert_equal total_planned.to_f, summary[:total_planned_distance_meters]

    # Verifica duração média
    assert_equal 3600, summary[:average_visit_duration_seconds]
  end

  def test_filters_by_date_range
    # Filtro por data exata: só @route_completed vence hoje (as outras vencem ontem e amanhã)
    report = Rotas::ReportBuilder.call(filters: { date_from: @base_date, date_to: @base_date })
    assert_equal 1, report[:routes].count
    assert_equal 1, report[:summary][:total_routes]
    assert_equal @route_completed.id, report[:routes].first.id

    # Intervalo de ontem a hoje: inclui as duas rotas
    report = Rotas::ReportBuilder.call(filters: { date_from: @base_date - 1.day, date_to: @base_date })
    assert_equal [@route_completed.id, @route_in_progress.id].sort, report[:routes].map(&:id).sort

    # Filtro por data anterior
    report = Rotas::ReportBuilder.call(filters: { date_from: @base_date - 1.day, date_to: @base_date - 1.day })
    assert_equal 1, report[:routes].count
    assert_equal @route_in_progress.id, report[:routes].first.id

    # Filtro por data posterior
    report = Rotas::ReportBuilder.call(filters: { date_from: @base_date + 1.day })
    assert_equal 1, report[:routes].count
    assert_equal @route_planned.id, report[:routes].first.id
  end

  def test_filters_by_status_and_seller
    # Filtro por status único
    report = Rotas::ReportBuilder.call(filters: { status: Rotas::Route::STATUS_COMPLETED })
    assert_equal 1, report[:routes].count
    assert_equal @route_completed.id, report[:routes].first.id

    # Filtro por status múltiplo
    report = Rotas::ReportBuilder.call(
      filters: { status: [Rotas::Route::STATUS_COMPLETED, Rotas::Route::STATUS_PLANNED] }
    )
    assert_equal 2, report[:routes].count

    # Filtro por vendedor
    report = Rotas::ReportBuilder.call(filters: { seller_uid: 'seller_001' })
    assert_equal 2, report[:routes].count
    report[:routes].each do |route|
      assert_equal 'seller_001', route.seller_uid
    end

    # Filtro por estado
    report = Rotas::ReportBuilder.call(filters: { state: 'SP' })
    assert_equal 2, report[:routes].count
  end

  def test_groups_seller_performance_metrics
    report = Rotas::ReportBuilder.call

    sellers = report[:sellers]
    assert_equal 2, sellers.count

    seller_001 = sellers.find { |s| s[:seller_uid] == 'seller_001' }
    seller_002 = sellers.find { |s| s[:seller_uid] == 'seller_002' }

    # Verifica seller_001: 2 rotas, 1 concluída
    assert_equal 'João Silva', seller_001[:seller_name]
    assert_equal 2, seller_001[:route_count]
    assert_equal 1, seller_001[:completed_route_count]

    # seller_001 tem 2 paradas (1 visited, 1 not_visited)
    assert_equal 2, seller_001[:total_stops]
    assert_equal 1, seller_001[:visited_stops]

    # Verifica seller_002: 1 rota, 0 concluídas
    assert_equal 'Maria Santos', seller_002[:seller_name]
    assert_equal 1, seller_002[:route_count]
    assert_equal 0, seller_002[:completed_route_count]
    assert_equal 1, seller_002[:total_stops]
    assert_equal 0, seller_002[:visited_stops]
  end

  def test_handles_empty_dataset_without_zero_division_errors
    # Limpa todas as rotas
    Rotas::Route.destroy_all

    # Deve retornar um relatório sem erros
    report = Rotas::ReportBuilder.call

    summary = report[:summary]
    assert_equal 0, summary[:total_routes]
    assert_equal 0, summary[:completed_routes]
    assert_equal 0.0, summary[:completion_rate_percent]
    assert_equal 0, summary[:total_stops]
    assert_equal 0, summary[:visited_stops]
    assert_equal 0.0, summary[:stop_completion_percent]
    assert_equal 0.0, summary[:feedback_coverage_percent]
    assert_equal 0.0, summary[:average_visit_duration_seconds]

    assert_empty report[:sellers]
    assert_empty report[:routes]
  end

  def test_filters_by_search_text
    report = Rotas::ReportBuilder.call(filters: { search: 'Cliente A' })

    # Deve encontrar a rota que contém Cliente A
    assert_equal 1, report[:routes].count
    assert_equal @route_completed.id, report[:routes].first.id

    # Busca por nome de rota
    report = Rotas::ReportBuilder.call(filters: { search: 'Concluída' })
    assert_equal 1, report[:routes].count
    assert_equal @route_completed.id, report[:routes].first.id
  end

  def test_eager_loads_associations
    # Verifica que as associações são carregadas
    report = Rotas::ReportBuilder.call
    routes = report[:routes]

    # Não deve fazer query adicional ao acessar route_stops
    routes.each do |route|
      assert route.association(:route_stops).loaded?
      assert route.association(:stop_attendances).loaded?
      assert route.association(:visit_events).loaded?
    end
  end

  def test_filters_by_route_type
    @route_planned.update!(assignment_type: 'seller_planned')

    report = Rotas::ReportBuilder.call(filters: { route_type: 'seller_planned' })
    assert_equal [@route_planned.id], report[:routes].map(&:id)

    report = Rotas::ReportBuilder.call(filters: { route_type: 'shared' })
    assert_equal 2, report[:routes].count

    report = Rotas::ReportBuilder.call(filters: { route_type: 'all' })
    assert_equal 3, report[:routes].count
  end

  def test_raises_invalid_filter_error_for_unparseable_date
    assert_raises(Rotas::InvalidFilterError) do
      Rotas::ReportBuilder.call(filters: { date_from: 'nao-e-data' })
    end
  end

  def test_sums_actual_distance_from_gps_events
    # Três pontos fora de ordem cronológica: o cálculo deve seguir recorded_at, não a ordem de criação
    events = [
      [-23.56052, -46.633308, 2.hours.ago],
      [-23.55052, -46.633308, 3.hours.ago],
      [-23.57052, -46.633308, 1.hour.ago]
    ].map do |lat, lng, recorded_at|
      { event_type: Rotas::VisitEvent::EVENT_LOCATION_SAMPLE, latitude: lat, longitude: lng, recorded_at: recorded_at }
    end
    # A coluna actual_distance_meters é gravada pela ingestão
    Rotas::IngestVisitEvents.call(route_id: @route_completed.id, events: events)

    # Dois saltos de 0,01° de latitude (~1.112 m cada)
    report = Rotas::ReportBuilder.call(filters: { status: Rotas::Route::STATUS_COMPLETED })
    assert_in_delta 2_224.0, report[:summary][:total_actual_distance_meters], 5.0
  end

  def test_ignores_attendances_without_checkout_in_average_duration
    # @attendance_not_visited não tem check-out: entra no relatório sem quebrar a média
    report = Rotas::ReportBuilder.call

    assert_equal 3600, report[:summary][:average_visit_duration_seconds]
    assert_equal 3600, report[:sellers].find { |s| s[:seller_uid] == 'seller_001' }[:average_visit_duration_seconds]
  end

  def test_call_class_method_delegates_to_instance
    report = Rotas::ReportBuilder.call(filters: { status: Rotas::Route::STATUS_COMPLETED })

    assert_equal 1, report[:routes].count
    assert report[:summary].is_a?(Hash)
    assert report[:sellers].is_a?(Array)
  end

  def test_handles_routes_without_stops
    # Cria uma rota sem paradas
    route_empty = Rotas::Route.create!(
      name: 'Rota Vazia',
      seller_uid: 'seller_003',
      seller_name: 'Pedro Costa',
      status: Rotas::Route::STATUS_ASSIGNED,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'MG'
    )

    report = Rotas::ReportBuilder.call

    summary = report[:summary]
    # Total de 4 rotas agora (3 + 1 nova)
    assert_equal 4, summary[:total_routes]
    # Total de 3 paradas ainda (rota vazia não tem paradas)
    assert_equal 3, summary[:total_stops]
  end

  def test_calculates_completion_rates_correctly
    # Cria uma rota com 4 paradas, 3 visitadas
    route = Rotas::Route.create!(
      name: 'Rota Teste Taxa',
      seller_uid: 'seller_test',
      seller_name: 'Teste',
      status: Rotas::Route::STATUS_IN_PROGRESS,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'SP'
    )

    3.times do |i|
      route.route_stops.create!(
        customer_id: "cust_test_#{i}",
        customer_name: "Cliente Teste #{i}",
        latitude: -23.55052 + (i * 0.01),
        longitude: -46.633308,
        order: i + 1,
        status: Rotas::RouteStop::STATUS_VISITED
      )
    end

    route.route_stops.create!(
      customer_id: 'cust_test_not_visited',
      customer_name: 'Cliente Não Visitado',
      latitude: -23.58052,
      longitude: -46.633308,
      order: 4,
      status: Rotas::RouteStop::STATUS_PENDING
    )

    report = Rotas::ReportBuilder.call(filters: { seller_uid: 'seller_test' })

    summary = report[:summary]
    # 3 visitadas de 4 = 75%
    assert_in_delta 75.0, summary[:stop_completion_percent], 0.01
  end

  def test_meta_reports_default_limit_and_no_truncation
    meta = Rotas::ReportBuilder.call[:meta]

    assert_equal 500, meta[:limit]
    assert_equal 3, meta[:total_matching_routes]
    assert_equal 3, meta[:returned_routes]
    assert_equal false, meta[:truncated]
  end

  def test_limit_is_clamped_to_the_maximum
    assert_equal 2_000, Rotas::ReportBuilder.call(filters: { limit: 99_999 })[:meta][:limit]
    assert_equal 2_000, Rotas::ReportBuilder::MAX_REPORT_LIMIT
    assert_equal 500, Rotas::ReportBuilder::DEFAULT_REPORT_LIMIT
  end

  def test_limit_accepts_numeric_text_and_blank
    assert_equal 2, Rotas::ReportBuilder.call(filters: { limit: '2' })[:meta][:limit]
    assert_equal 500, Rotas::ReportBuilder.call(filters: { limit: '' })[:meta][:limit]
    assert_equal 500, Rotas::ReportBuilder.call(filters: { limit: nil })[:meta][:limit]
  end

  def test_invalid_limit_raises_invalid_filter_error
    ['abc', '0', 0, -5, '1.5', '10x'].each do |limit|
      assert_raises(Rotas::InvalidFilterError, "limit #{limit.inspect}") do
        Rotas::ReportBuilder.call(filters: { limit: limit })
      end
    end
  end

  def test_truncates_the_list_keeping_the_newest_routes_first
    report = Rotas::ReportBuilder.call(filters: { limit: 2 })

    assert_equal [@route_planned.id, @route_in_progress.id], report[:routes].map(&:id)
    assert_equal 3, report[:meta][:total_matching_routes]
    assert_equal 2, report[:meta][:returned_routes]
    assert_equal true, report[:meta][:truncated]
    assert_equal 2, report[:meta][:limit]
  end

  def test_kpis_cover_the_full_filtered_set_when_the_list_is_truncated
    full = Rotas::ReportBuilder.call
    truncated = Rotas::ReportBuilder.call(filters: { limit: 1 })

    assert_equal 1, truncated[:routes].size
    assert_equal full[:summary], truncated[:summary]
    assert_equal full[:sellers], truncated[:sellers]
    assert_equal 3, truncated[:summary][:total_routes]
  end

  def test_meta_counts_the_filtered_set_not_the_whole_table
    meta = Rotas::ReportBuilder.call(filters: { seller_uid: 'seller_001', limit: 1 })[:meta]

    assert_equal 2, meta[:total_matching_routes]
    assert_equal 1, meta[:returned_routes]
    assert_equal true, meta[:truncated]
  end

  def test_seller_name_comes_from_the_most_recent_route
    Rotas::Route.create!(
      name: 'Nova', seller_uid: 'seller_001', seller_name: 'João S. (novo nome)', status: Rotas::Route::STATUS_PLANNED
    )

    sellers = Rotas::ReportBuilder.call[:sellers]

    assert_equal %w[seller_001 seller_002], sellers.map { |seller| seller[:seller_uid] }
    assert_equal 'João S. (novo nome)', sellers.first[:seller_name]
    assert_equal 3, sellers.first[:route_count]
  end

  def test_sellers_are_ordered_by_most_recent_route
    sellers = Rotas::ReportBuilder.call[:sellers]

    # seller_001 tem a rota mais recente (@route_planned)
    assert_equal %w[seller_001 seller_002], sellers.map { |seller| seller[:seller_uid] }
  end

  def test_seller_without_stops_has_zero_metrics
    Rotas::Route.create!(name: 'Sem paradas', seller_uid: 'seller_003', seller_name: 'Ana', status: Rotas::Route::STATUS_PLANNED)

    sellers = Rotas::ReportBuilder.call[:sellers]
    ana = sellers.find { |seller| seller[:seller_uid] == 'seller_003' }

    assert_equal 1, ana[:route_count]
    assert_equal 0, ana[:total_stops]
    assert_equal 0, ana[:visited_stops]
    assert_equal 0.0, ana[:completion_percent]
    assert_equal 0, ana[:average_visit_duration_seconds]
  end

  def test_summary_sums_distances_from_columns
    @route_completed.update!(actual_distance_meters: 1_500.5)
    @route_planned.update!(actual_distance_meters: 500.25)

    summary = Rotas::ReportBuilder.call[:summary]

    assert_in_delta 2_000.75, summary[:total_actual_distance_meters], 0.001
    assert_in_delta 100_000.0, summary[:total_planned_distance_meters], 0.001
  end
end
