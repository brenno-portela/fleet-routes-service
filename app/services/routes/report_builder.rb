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

    def fetch_and_filter_routes(filters)
      query = Route.includes(:route_stops, :stop_attendances, :visit_events)

      query = query.due_date_between(filters[:date_from], filters[:date_to])

      # Filtro por status (single ou list)
      if filters[:status].present?
        statuses = Array(filters[:status])
        query = query.where(status: statuses)
      end

      # Filtro por vendedor
      if filters[:seller_uid].present?
        query = query.where(seller_uid: filters[:seller_uid])
      end

      # Filtro por estado (UF)
      if filters[:state].present?
        query = query.where(state: filters[:state].to_s.upcase)
      end

      if filters[:route_type].present? && filters[:route_type].to_s != 'all'
        query = query.where(assignment_type: filters[:route_type].to_s)
      end

      query.search(filters[:search]).order(created_at: :desc)
    end

    def build_summary(routes)
      total_routes = routes.count
      completed_routes = routes.count { |r| r.status == Route::STATUS_COMPLETED }

      all_stops = routes.flat_map(&:route_stops)
      total_stops = all_stops.count
      visited_stops = all_stops.count { |s| s.status == RouteStop::STATUS_VISITED }
      reported_stops = all_stops.count { |s| RouteStop::REPORTED_STATUSES.include?(s.status) }

      durations = routes.flat_map(&:stop_attendances).filter_map(&:visit_duration_seconds)

      {
        total_routes: total_routes,
        completed_routes: completed_routes,
        completion_rate_percent: safe_division(completed_routes * 100.0, total_routes),
        total_stops: total_stops,
        visited_stops: visited_stops,
        stop_completion_percent: safe_division(visited_stops * 100.0, total_stops),
        feedback_coverage_percent: safe_division(reported_stops * 100.0, total_stops),
        total_actual_distance_meters: routes.sum(&:actual_distance_meters),
        total_planned_distance_meters: routes.sum { |r| r.estimated_distance_meters.to_f },
        average_visit_duration_seconds: average(durations)
      }
    end

    def build_seller_metrics(routes)
      sellers_hash = {}

      routes.each do |route|
        seller_uid = route.seller_uid
        seller_name = route.seller_name

        if sellers_hash[seller_uid].nil?
          sellers_hash[seller_uid] = {
            seller_uid: seller_uid,
            seller_name: seller_name,
            route_count: 0,
            completed_route_count: 0,
            total_stops: 0,
            visited_stops: 0,
            visit_durations: []
          }
        end

        seller_data = sellers_hash[seller_uid]
        seller_data[:route_count] += 1
        seller_data[:completed_route_count] += 1 if route.status == Route::STATUS_COMPLETED

        route.route_stops.each do |stop|
          seller_data[:total_stops] += 1
          seller_data[:visited_stops] += 1 if stop.status == RouteStop::STATUS_VISITED

          stop.stop_attendances.each do |attendance|
            duration = attendance.visit_duration_seconds
            seller_data[:visit_durations] << duration if duration.present?
          end
        end
      end

      sellers_hash.values.map do |seller_data|
        {
          seller_uid: seller_data[:seller_uid],
          seller_name: seller_data[:seller_name],
          route_count: seller_data[:route_count],
          completed_route_count: seller_data[:completed_route_count],
          total_stops: seller_data[:total_stops],
          visited_stops: seller_data[:visited_stops],
          completion_percent: safe_division(seller_data[:visited_stops] * 100.0, seller_data[:total_stops]),
          average_visit_duration_seconds: average(seller_data[:visit_durations])
        }
      end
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
