# frozen_string_literal: true

module Rotas
  module Report
    # Métricas por vendedor, com agregação SQL sobre o conjunto filtrado completo.
    # Ordem: vendedor com a rota mais recente primeiro (equivale à ordem da primeira aparição em created_at desc).
    class SellerMetrics
      def self.call(scope)
        new(scope).call
      end

      def initialize(scope)
        @scope = scope
      end

      def call
        rows = seller_rows
        return [] if rows.empty?

        uids = rows.map(&:first)
        names = latest_names(uids)
        stops = stop_counts
        durations = average_durations

        rows.map { |row| build(row, names[row.first], stops[row.first], durations[row.first]) }
      end

      private

      def build(row, name, stop_counts, duration)
        uid, routes, completed = row
        total = stop_counts.values.sum
        visited = stop_counts[Rotas::RouteStop::STATUS_VISITED]

        {
          seller_uid: uid,
          seller_name: name,
          route_count: routes,
          completed_route_count: completed,
          total_stops: total,
          visited_stops: visited,
          completion_percent: Calculations.safe_division(visited * 100.0, total),
          average_visit_duration_seconds: Calculations.rounded_average(duration)
        }
      end

      def seller_rows
        completed = Rotas::Route.connection.quote(Rotas::Route::STATUS_COMPLETED)

        @scope.group(:seller_uid)
              .order(Arel.sql('MAX(rotas_routes.created_at) DESC, MAX(rotas_routes.id) DESC'))
              .pluck(:seller_uid, Arel.sql('COUNT(*)'),
                     Arel.sql("SUM(CASE WHEN rotas_routes.status = #{completed} THEN 1 ELSE 0 END)"))
              .map { |uid, routes, completed_count| [uid, routes.to_i, completed_count.to_i] }
      end

      # O nome vem da rota mais recente de cada vendedor (MAX(seller_name) mudaria o resultado após uma troca de nome)
      def latest_names(uids)
        @scope.where(seller_uid: uids).order(created_at: :desc, id: :desc).pluck(:seller_uid, :seller_name)
              .each_with_object({}) { |(uid, name), names| names[uid] = name unless names.key?(uid) }
      end

      # { seller_uid => { status => quantidade } }; vendedor sem paradas devolve zeros
      def stop_counts
        counts = Hash.new { |hash, uid| hash[uid] = Hash.new(0) }
        Rotas::RouteStop.joins(:route).where(route_id: @scope.select(:id)).group('rotas_routes.seller_uid',
                                                                                 'rotas_route_stops.status')
                        .count.each do |(uid, status), count|
          counts[uid][status] = count
        end
        counts
      end

      def average_durations
        Rotas::StopAttendance.joins(route_stop: :route).where(rotas_route_stops: { route_id: @scope.select(:id) })
                             .group('rotas_routes.seller_uid').average(:visit_duration_seconds)
      end
    end
  end
end
