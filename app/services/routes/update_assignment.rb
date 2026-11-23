# frozen_string_literal: true

module Routes
  # Serviço para atualizar atribuições de rotas com integridade transacional e proteção de auditoria.
  # Utiliza lock pessimista para evitar race conditions e valida modificações em rotas executadas.
  class UpdateAssignment
    DEFAULT_TARGET_COMPLETION_PERCENT = 90
    # Deslocamento temporário de `order` para reordenar sem violar o índice único [route_id, order]
    REORDER_OFFSET = 1_000
    STOP_ATTRIBUTES = %i[customer_name latitude longitude address phone email].freeze
    AUDIT_LOCK_MESSAGE = 'Esta rota já possui check-in, feedback ou navegação registrada. ' \
                         'Para preservar a auditoria, somente os detalhes administrativos podem ser editados.'
    COORDINATE_SCALE = 7

    def self.call(**kwargs)
      new.call(**kwargs)
    end

    def call(route: nil, route_id: nil, seller_uid:, seller_name: nil, seller_email: nil,
             due_date:, name: nil, target_completion_percent: nil, notes: nil, customers:,
             estimate: nil, current_user_uid: nil, current_user_name: nil)
      # Resolva route a partir de route_id se necessário
      route ||= find_route(route_id)

      # Validações pré-transação
      validate_customers(customers)
      validate_seller_uid(seller_uid)
      due_date = parse_due_date(due_date)
      target_completion_percent = parse_target_completion_percent(target_completion_percent)

      # Executar dentro da transação com lock pessimista
      route.with_lock do
        perform_update(
          route, seller_uid, seller_name, seller_email, due_date, name,
          target_completion_percent, notes, customers, estimate,
          current_user_uid, current_user_name
        )
      end

      route.reload
    end

    private

    def find_route(route_id)
      if route_id.nil?
        raise Routes::RouteNotFoundError, 'Rota não encontrada.'
      end

      Route.find_by(id: route_id) || (raise Routes::RouteNotFoundError, 'Rota não encontrada.')
    end

    def validate_customers(customers)
      raise Routes::InvalidAssignmentError, 'Selecione pelo menos um cliente para a rota.' if customers.empty?

      if customers.size > RouteStop::MAX_STOPS_PER_ROUTE
        raise Routes::InvalidAssignmentError,
              "Uma rota aceita no máximo #{RouteStop::MAX_STOPS_PER_ROUTE} clientes."
      end

      customer_ids = customers.map { |c| (c[:customer_id] || c['customer_id']).to_s }
      if customer_ids.uniq.size != customer_ids.size
        raise Routes::InvalidAssignmentError, 'Um mesmo cliente não pode aparecer duas vezes na mesma rota.'
      end

      customers.each do |customer|
        customer_name = customer[:customer_name] || customer['customer_name'] || 'Desconhecido'
        lat = customer[:latitude] || customer['latitude']
        lng = customer[:longitude] || customer['longitude']

        unless Routes::HaversineDistance.valid_coordinates?(lat, lng)
          raise Routes::InvalidAssignmentError,
                "O cliente #{customer_name} precisa ter coordenadas válidas antes de entrar na rota."
        end
      end
    end

    def validate_seller_uid(seller_uid)
      raise Routes::InvalidAssignmentError, 'Informe o vendedor responsável pela rota.' if seller_uid.blank?
    end

    # Sem isso, um valor inválido vira nil na atribuição e a rota é salva sem data
    def parse_due_date(due_date)
      raise Routes::InvalidAssignmentError, 'Informe a data de vencimento da rota.' if due_date.blank?

      Routes::BrazilianDate.parse(due_date) ||
        raise(Routes::InvalidAssignmentError, "Data de vencimento inválida: #{due_date}. Use o formato DD/MM/AAAA.")
    end

    # Aceita inteiro ou texto numérico (JSON com aspas, formulário); nil/vazio usa o padrão
    def parse_target_completion_percent(value)
      return DEFAULT_TARGET_COMPLETION_PERCENT if value.blank?

      percent = Integer(value.to_s, 10, exception: false)
      return percent if percent&.between?(1, 100)

      raise Routes::InvalidAssignmentError, 'A meta de conclusão deve ser um número inteiro entre 1 e 100.'
    end

    def perform_update(route, seller_uid, seller_name, seller_email, due_date, name,
                       target_completion_percent, notes, customers, estimate,
                       current_user_uid, current_user_name)
      current_customer_ids = route.route_stops.ordered.pluck(:customer_id)
      requested_customer_ids = customers.map { |c| (c[:customer_id] || c['customer_id']).to_s }

      seller_changed = route.seller_uid.to_s != seller_uid.to_s
      stops_changed = current_customer_ids != requested_customer_ids
      executed = route.recorded_execution?

      # Audit lock rule: rota executada só aceita edição dos detalhes administrativos.
      # customer_data_changed? só roda com a mesma lista de clientes (curto-circuito), então toda parada existe.
      if executed && (stops_changed || seller_changed || customer_data_changed?(route, customers))
        raise Routes::AuditedRouteModificationError, AUDIT_LOCK_MESSAGE
      end

      # Sincroniza mesmo sem mudança na lista: correções de endereço/coordenadas de um cliente também precisam ser gravadas
      synchronize_stops(route, customers) unless executed

      route.seller_uid = seller_uid.to_s
      route.seller_name = seller_name if seller_name.present?
      route.seller_email = seller_email if seller_email.present?
      route.due_date = due_date
      route.name = name.present? ? name : "Rota #{Routes::BrazilianDate.format_date(due_date)}"
      route.target_completion_percent = target_completion_percent
      route.target_completed_stops = ((customers.size * target_completion_percent) / 100.0).ceil
      route.assignment_notes = notes if notes.present?
      route.last_edited_by_uid = current_user_uid if current_user_uid.present?
      route.last_edited_by_name = current_user_name if current_user_name.present?
      apply_estimate(route, estimate) unless executed

      route.save!
    end

    def customer_data_changed?(route, customers)
      stops = route.route_stops.index_by(&:customer_id)

      customers.any? do |customer|
        stop = stops[(customer[:customer_id] || customer['customer_id']).to_s]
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

    def apply_estimate(route, estimate)
      return if estimate.blank?

      route.estimated_distance_meters = estimate[:distance_meters] if estimate[:distance_meters].present?
      route.estimated_duration_seconds = estimate[:duration_seconds] if estimate[:duration_seconds].present?
    end

    def synchronize_stops(route, customers)
      requested_customer_ids = customers.map { |c| (c[:customer_id] || c['customer_id']).to_s }

      # Remove primeiro: libera as posições e o limite de paradas antes de criar novas
      route.route_stops.where.not(customer_id: requested_customer_ids).destroy_all

      order_column = RouteStop.connection.quote_column_name('order')
      RouteStop.where(route_id: route.id).update_all("#{order_column} = #{order_column} + #{REORDER_OFFSET}")

      # Recarrega para o dirty tracking enxergar a ordem deslocada; senão `order` igual ao antigo não seria gravado
      existing_stops = route.route_stops.reload.index_by(&:customer_id)

      customers.each_with_index do |customer, idx|
        customer_id = (customer[:customer_id] || customer['customer_id']).to_s
        attributes = stop_attributes(customer).merge(order: idx + 1)

        if (stop = existing_stops[customer_id])
          stop.update!(attributes)
        else
          route.route_stops.create!(attributes.merge(customer_id: customer_id, status: RouteStop::STATUS_PENDING))
        end
      end
    end

    # Só os campos enviados: um campo opcional omitido não apaga o valor já gravado na parada
    def stop_attributes(customer)
      STOP_ATTRIBUTES.each_with_object({}) do |key, attributes|
        if customer.key?(key)
          attributes[key] = customer[key]
        elsif customer.key?(key.to_s)
          attributes[key] = customer[key.to_s]
        end
      end
    end
  end
end
