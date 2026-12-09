# frozen_string_literal: true

module Rotas
  # Serviço para construir relatórios analíticos de rotas com cálculo de KPIs.
  # Aplica filtros e devolve: a lista de rotas (limitada por `limit`), os KPIs gerais e por vendedor
  # (sempre sobre o conjunto filtrado completo, via Rotas::Report::Summary e SellerMetrics) e `meta`.
  class ReportBuilder
    DEFAULT_REPORT_LIMIT = 500
    MAX_REPORT_LIMIT = 2_000

    def self.call(filters: {})
      new.call(filters: filters)
    end

    def call(filters: {})
      limit = resolve_limit(filters[:limit])
      scope = filtered_scope(filters)
      routes = scope.includes(:visit_events, :stop_attendances, route_stops: :stop_attendances)
                    .order(created_at: :desc).limit(limit).to_a

      {
        routes: routes,
        summary: Report::Summary.call(scope),
        sellers: Report::SellerMetrics.call(scope),
        meta: build_meta(scope.count, routes.size, limit)
      }
    end

    private

    # Os escopos de Rotas::Route ignoram filtros vazios; status aceita um valor ou uma lista
    def filtered_scope(filters)
      query = Rotas::Route.due_date_between(filters[:date_from], filters[:date_to])
                          .by_status(filters[:status])
                          .by_seller(filters[:seller_uid])
                          .by_state(filters[:state])

      filter_route_type(query, filters[:route_type]).search(filters[:search])
    end

    def filter_route_type(query, route_type)
      return query if route_type.blank? || route_type.to_s == 'all'

      query.where(assignment_type: route_type.to_s)
    end

    # Sem valor: padrão; inteiro (ou texto numérico) > 0: ajustado ao máximo; qualquer outro: erro
    def resolve_limit(value)
      return DEFAULT_REPORT_LIMIT if value.nil? || value.to_s.strip.empty?

      limit = Integer(value.to_s, 10, exception: false)
      return [limit, MAX_REPORT_LIMIT].min if limit&.positive?

      raise Rotas::InvalidFilterError, "Limite inválido: #{value}. Use um inteiro maior que zero."
    end

    def build_meta(total_matching, returned, limit)
      {
        total_matching_routes: total_matching,
        returned_routes: returned,
        truncated: total_matching > returned,
        limit: limit
      }
    end
  end
end
