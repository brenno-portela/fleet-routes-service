# frozen_string_literal: true

module Routes
  module Report
    # KPIs gerais do relatório, calculados com agregação SQL sobre o conjunto filtrado completo
    # (sem includes e sem limit): a lista de rotas pode ser truncada, os KPIs não.
    class Summary
      def self.call(scope)
        new(scope).call
      end

      def initialize(scope)
        @scope = scope
      end

      # Chaves na mesma ordem do relatório original: rotas, paradas, distâncias e duração
      def call
        { **route_totals, **stop_totals, **distance_and_duration_totals }
      end

      private

      def route_totals
        total = @scope.count
        completed = @scope.where(status: Route::STATUS_COMPLETED).count

        {
          total_routes: total,
          completed_routes: completed,
          completion_rate_percent: Calculations.safe_division(completed * 100.0, total)
        }
      end

      def stop_totals
        counts = RouteStop.where(route_id: route_ids).group(:status).count
        total = counts.values.sum
        visited = counts.fetch(RouteStop::STATUS_VISITED, 0)
        reported = RouteStop::REPORTED_STATUSES.sum { |status| counts.fetch(status, 0) }

        {
          total_stops: total,
          visited_stops: visited,
          stop_completion_percent: Calculations.safe_division(visited * 100.0, total),
          feedback_coverage_percent: Calculations.safe_division(reported * 100.0, total)
        }
      end

      def distance_and_duration_totals
        average = StopAttendance.joins(:route_stop).where(route_stops: { route_id: route_ids })
                                .average(:visit_duration_seconds)

        {
          total_actual_distance_meters: @scope.sum(:actual_distance_meters).to_f,
          total_planned_distance_meters: @scope.sum(:estimated_distance_meters).to_f,
          average_visit_duration_seconds: Calculations.rounded_average(average)
        }
      end

      def route_ids
        @scope.select(:id)
      end
    end
  end
end
