# frozen_string_literal: true

module Routes
  # Cria uma rota com suas paradas em uma única transação, reutilizando as mesmas validações
  # de entrada de Routes::UpdateAssignment (Routes::AssignmentInput).
  class CreateRoute
    include AssignmentInput

    ROUTE_TYPES = %w[shared seller_planned].freeze
    DEFAULT_ROUTE_TYPE = 'shared'

    def self.call(**)
      new.call(**)
    end

    # `external_id` é aceito para compatibilidade com o contrato da API, mas o schema atual não tem
    # coluna para ele; por isso, assim como qualquer outra chave desconhecida, é ignorado.
    def call(seller_uid: nil, due_date: nil, customers: [], seller_name: nil, seller_email: nil, name: nil,
             target_completion_percent: nil, notes: nil, route_type: nil, estimate: nil,
             current_user_uid: nil, current_user_name: nil, **_unsupported)
      customers = Array(customers)

      # Mesma ordem de validação do UpdateAssignment: clientes, vendedor, vencimento e meta
      validate_customers(customers)
      validate_seller_uid(seller_uid)
      due = parse_due_date(due_date)
      percent = parse_target_completion_percent(target_completion_percent)
      type = parse_route_type(route_type)

      attributes = {
        seller_uid: seller_uid.to_s, seller_name: seller_name, seller_email: seller_email,
        assignment_type: type, assignment_notes: notes.presence, status: Route::STATUS_ASSIGNED,
        created_by_uid: current_user_uid, created_by_name: current_user_name
      }
      attributes.merge!(schedule_attributes(due, percent, customers.size, name), estimate_attributes(estimate))

      persist(attributes, customers).reload
    end

    private

    def schedule_attributes(due_date, percent, stops_count, name)
      {
        due_date: due_date,
        name: name.presence || "Rota #{Routes::BrazilianDate.format_date(due_date)}",
        target_completion_percent: percent,
        target_completed_stops: ((stops_count * percent) / 100.0).ceil
      }
    end

    def persist(attributes, customers)
      ActiveRecord::Base.transaction do
        route = Route.create!(attributes)
        customers.each_with_index do |customer, index|
          route.route_stops.create!(
            stop_attributes(customer).merge(
              customer_id: customer_value(customer, :customer_id).to_s,
              order: index + 1,
              status: RouteStop::STATUS_PENDING
            )
          )
        end
        route
      end
    end

    def parse_route_type(route_type)
      return DEFAULT_ROUTE_TYPE if route_type.blank?
      return route_type.to_s if ROUTE_TYPES.include?(route_type.to_s)

      raise Routes::InvalidAssignmentError, "Tipo de rota inválido. Use #{ROUTE_TYPES.join(' ou ')}."
    end

    def estimate_attributes(estimate)
      return {} if estimate.blank?

      data = estimate.to_h.with_indifferent_access
      {
        estimated_distance_meters: data[:distance_meters].presence,
        estimated_duration_seconds: data[:duration_seconds].presence
      }.compact
    end
  end
end
