# frozen_string_literal: true

module Routes
  # Serviço para construir relatórios analíticos de rotas com cálculo de KPIs.
  # Aplica filtros, agrega dados de rotas/paradas/frequências e calcula métricas por vendedor.
  class ReportBuilder
    def self.call(filters: {})
      new.call(filters: filters)
    end

    def call(filters: {})
      routes = fetch_and_filter_routes(filters)

      {
        routes: routes,
        summary: build_summary(routes),
        sellers: build_seller_metrics(routes)
      }
    end

    private

    # Os escopos de Route ignoram filtros vazios; status aceita um valor ou uma lista
    def fetch_and_filter_routes(filters)
      query = Route.includes(:route_stops, :stop_attendances, :visit_events)
                   .due_date_between(filters[:date_from], filters[:date_to])
                   .by_status(filters[:status])
                   .by_seller(filters[:seller_uid])
                   .by_state(filters[:state])

      filter_route_type(query, filters[:route_type]).search(filters[:search]).order(created_at: :desc)
    end

    def filter_route_type(query, route_type)
      return query if route_type.blank? || route_type.to_s == 'all'

      query.where(assignment_type: route_type.to_s)
    end

    # Chaves na mesma ordem do relatório original: rotas, paradas, distâncias e duração
    def build_summary(routes)
      stops = routes.flat_map(&:route_stops)

      { **route_totals(routes), **stop_totals(stops), **distance_and_duration_totals(routes) }
    end

    def route_totals(routes)
      total = routes.count
      completed = routes.count { |route| route.status == Route::STATUS_COMPLETED }

      {
        total_routes: total,
        completed_routes: completed,
        completion_rate_percent: safe_division(completed * 100.0, total)
      }
    end

    def stop_totals(stops)
      total = stops.count
      visited = count_visited(stops)
      reported = stops.count { |stop| RouteStop::REPORTED_STATUSES.include?(stop.status) }

      {
        total_stops: total,
        visited_stops: visited,
        stop_completion_percent: safe_division(visited * 100.0, total),
        feedback_coverage_percent: safe_division(reported * 100.0, total)
      }
    end

    def distance_and_duration_totals(routes)
      durations = routes.flat_map(&:stop_attendances).filter_map(&:visit_duration_seconds)

      {
        total_actual_distance_meters: routes.sum { |route| route.actual_distance_meters.to_f },
        total_planned_distance_meters: routes.sum { |route| route.estimated_distance_meters.to_f },
        average_visit_duration_seconds: average(durations)
      }
    end

    # group_by preserva a ordem em que cada vendedor aparece pela primeira vez
    def build_seller_metrics(routes)
      routes.group_by(&:seller_uid).map do |seller_uid, seller_routes|
        seller_metrics(seller_uid, seller_routes)
      end
    end

    def seller_metrics(seller_uid, seller_routes)
      stops = seller_routes.flat_map(&:route_stops)
      visited = count_visited(stops)

      {
        seller_uid: seller_uid,
        seller_name: seller_routes.first.seller_name,
        route_count: seller_routes.size,
        completed_route_count: seller_routes.count { |route| route.status == Route::STATUS_COMPLETED },
        total_stops: stops.size,
        visited_stops: visited,
        completion_percent: safe_division(visited * 100.0, stops.size),
        average_visit_duration_seconds: average(seller_durations(stops))
      }
    end

    def seller_durations(stops)
      stops.flat_map(&:stop_attendances).filter_map(&:visit_duration_seconds)
    end

    def count_visited(stops)
      stops.count { |stop| stop.status == RouteStop::STATUS_VISITED }
    end

    def average(values)
      return 0 if values.empty?

      (values.sum.to_f / values.size).round
    end

    def safe_division(numerator, denominator)
      return 0.0 if denominator.zero? || numerator.zero?

      (numerator / denominator).round(2)
    end
  end
end
