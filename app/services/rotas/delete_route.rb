# frozen_string_literal: true

module Rotas
  # Serviço para deletar rotas com integridade transacional e lock pessimista.
  # Cascateia a deleção de paradas (route_stops), frequências de visitação (stop_attendances)
  # e eventos de visitação (visit_events). Rotas com execução registrada não podem ser excluídas
  # (trava de auditoria).
  class DeleteRoute
    AUDIT_LOCK_MESSAGE = 'Rota com execução registrada não pode ser excluída.'

    def self.call(route_or_id)
      new.call(route_or_id)
    end

    def call(route_or_id)
      route = find_route(route_or_id)

      route.with_lock do
        raise Rotas::AuditedRouteModificationError, AUDIT_LOCK_MESSAGE if route.recorded_execution?

        route.destroy!
      end

      true
    end

    private

    def find_route(route_or_id)
      case route_or_id
      when Rotas::Route
        route_or_id
      when Integer, String
        Rotas::Route.find_by(id: route_or_id) ||
          (raise Rotas::RouteNotFoundError, 'Não foi possível identificar a rota a excluir.')
      else
        raise Rotas::RouteNotFoundError, 'Não foi possível identificar a rota a excluir.'
      end
    end
  end
end
