# frozen_string_literal: true

module Rotas
  # Serviço para atualizar atribuições de rotas com integridade transacional e proteção de auditoria.
  # Utiliza lock pessimista para evitar race conditions e valida modificações em rotas executadas.
  class UpdateAssignment
    include AssignmentInput

    # Deslocamento temporário de `order` para reordenar sem violar o índice único [route_id, order]
    REORDER_OFFSET = 1_000
    AUDIT_LOCK_MESSAGE = 'Esta rota já possui check-in, feedback ou navegação registrada. ' \
                         'Para preservar a auditoria, somente os detalhes administrativos podem ser editados.'
    COORDINATE_SCALE = 7

    # Dados já validados da atribuição, para não repassar 12 argumentos entre os métodos
    Assignment = Data.define(
      :seller_uid, :seller_name, :seller_email, :due_date, :name, :target_completion_percent,
      :notes, :customers, :estimate, :current_user_uid, :current_user_name
    )

    def self.call(**)
      new.call(**)
    end

    def call(seller_uid:, due_date:, customers:, route: nil, route_id: nil, seller_name: nil, seller_email: nil,
             name: nil, target_completion_percent: nil, notes: nil, estimate: nil,
             current_user_uid: nil, current_user_name: nil)
      route ||= find_route(route_id)

      # Validações pré-transação, nesta ordem: clientes, vendedor, vencimento e meta
      validate_customers(customers)
      validate_seller_uid(seller_uid)
      assignment = Assignment.new(
        seller_uid: seller_uid, seller_name: seller_name, seller_email: seller_email,
        due_date: parse_due_date(due_date), name: name,
        target_completion_percent: parse_target_completion_percent(target_completion_percent),
        notes: notes, customers: customers, estimate: estimate,
        current_user_uid: current_user_uid, current_user_name: current_user_name
      )

      route.with_lock { perform_update(route, assignment) }
      route.reload
    end

    private

    def find_route(route_id)
      raise Rotas::RouteNotFoundError, 'Rota não encontrada.' if route_id.nil?

      Rotas::Route.find_by(id: route_id) || (raise Rotas::RouteNotFoundError, 'Rota não encontrada.')
    end

    def perform_update(route, assignment)
      executed = route.recorded_execution?

      # Trava de auditoria: rota executada só aceita edição dos detalhes administrativos
      ensure_audit_allows_update!(route, assignment) if executed

      # Sincroniza mesmo sem mudança na lista: correções de endereço/coordenadas
      # de um cliente também precisam ser gravadas
      synchronize_stops(route, assignment.customers) unless executed

      assign_route_attributes(route, assignment)
      apply_estimate(route, assignment.estimate) unless executed
      route.save!
    end

    def ensure_audit_allows_update!(route, assignment)
      return unless route_changes?(route, assignment)

      raise Rotas::AuditedRouteModificationError, AUDIT_LOCK_MESSAGE
    end

    # customer_data_changed? só roda com a mesma lista de clientes (curto-circuito), então toda parada existe
    def route_changes?(route, assignment)
      stops_changed?(route, assignment.customers) ||
        route.seller_uid.to_s != assignment.seller_uid.to_s ||
        customer_data_changed?(route, assignment.customers)
    end

    def stops_changed?(route, customers)
      route.route_stops.ordered.pluck(:customer_id) != customer_ids(customers)
    end

    def customer_data_changed?(route, customers)
      stops = route.route_stops.index_by(&:customer_id)

      customers.any? do |customer|
        stop = stops[customer_value(customer, :customer_id).to_s]
        stop_attributes(customer).any? { |key, value| !same_value?(stop.public_send(key), value) }
      end
    end

    # Coordenadas comparadas na escala da coluna (decimal 10,7); texto vazio equivale a nulo
    def same_value?(stored, requested)
      if stored.is_a?(Numeric)
        requested.present? && BigDecimal(stored.to_s) == BigDecimal(requested.to_s).round(COORDINATE_SCALE)
      else
        stored.to_s.strip == requested.to_s.strip
      end
    end

    def assign_route_attributes(route, assignment)
      route.seller_uid = assignment.seller_uid.to_s
      assign_if_present(route, :seller_name, assignment.seller_name)
      assign_if_present(route, :seller_email, assignment.seller_email)
      assign_if_present(route, :assignment_notes, assignment.notes)
      assign_if_present(route, :last_edited_by_uid, assignment.current_user_uid)
      assign_if_present(route, :last_edited_by_name, assignment.current_user_name)
      assign_schedule(route, assignment)
    end

    def assign_schedule(route, assignment)
      percent = assignment.target_completion_percent

      route.due_date = assignment.due_date
      route.name = assignment.name.presence || "Rota #{Rotas::BrazilianDate.format_date(assignment.due_date)}"
      route.target_completion_percent = percent
      route.target_completed_stops = ((assignment.customers.size * percent) / 100.0).ceil
    end

    def apply_estimate(route, estimate)
      return if estimate.blank?

      assign_if_present(route, :estimated_distance_meters, estimate[:distance_meters])
      assign_if_present(route, :estimated_duration_seconds, estimate[:duration_seconds])
    end

    def assign_if_present(route, attribute, value)
      route.public_send("#{attribute}=", value) if value.present?
    end

    def synchronize_stops(route, customers)
      # Remove primeiro: libera as posições e o limite de paradas antes de criar novas
      route.route_stops.where.not(customer_id: customer_ids(customers)).destroy_all
      shift_stop_orders(route)

      # Recarrega para o dirty tracking enxergar a ordem deslocada; senão `order` igual ao antigo não seria gravado
      existing_stops = route.route_stops.reload.index_by(&:customer_id)

      customers.each_with_index do |customer, idx|
        upsert_stop(route, existing_stops, customer, idx + 1)
      end
    end

    def shift_stop_orders(route)
      order_column = Rotas::RouteStop.connection.quote_column_name('order')
      Rotas::RouteStop.where(route_id: route.id).update_all("#{order_column} = #{order_column} + #{REORDER_OFFSET}")
    end

    def upsert_stop(route, existing_stops, customer, position)
      customer_id = customer_value(customer, :customer_id).to_s
      attributes = stop_attributes(customer).merge(order: position)
      stop = existing_stops[customer_id]
      return stop.update!(attributes) if stop

      route.route_stops.create!(attributes.merge(customer_id: customer_id, status: Rotas::RouteStop::STATUS_PENDING))
    end
  end
end
