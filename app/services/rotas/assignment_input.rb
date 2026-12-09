# frozen_string_literal: true

module Rotas
  # Validação e leitura dos dados de entrada de uma atribuição de rota: clientes, vendedor, vencimento e meta.
  # Incluído em Rotas::UpdateAssignment; os métodos ficam privados na classe.
  module AssignmentInput
    DEFAULT_TARGET_COMPLETION_PERCENT = 90
    STOP_ATTRIBUTES = %i[customer_name latitude longitude address phone email].freeze

    private

    def validate_customers(customers)
      raise Rotas::InvalidAssignmentError, 'Selecione pelo menos um cliente para a rota.' if customers.empty?

      validate_customer_count(customers)
      validate_unique_customers(customers)
      customers.each { |customer| validate_coordinates(customer) }
    end

    def validate_customer_count(customers)
      return if customers.size <= Rotas::RouteStop::MAX_STOPS_PER_ROUTE

      raise Rotas::InvalidAssignmentError,
            "Uma rota aceita no máximo #{Rotas::RouteStop::MAX_STOPS_PER_ROUTE} clientes."
    end

    def validate_unique_customers(customers)
      ids = customer_ids(customers)
      return if ids.uniq.size == ids.size

      raise Rotas::InvalidAssignmentError, 'Um mesmo cliente não pode aparecer duas vezes na mesma rota.'
    end

    def validate_coordinates(customer)
      latitude = customer_value(customer, :latitude)
      longitude = customer_value(customer, :longitude)
      return if Rotas::HaversineDistance.valid_coordinates?(latitude, longitude)

      customer_name = customer_value(customer, :customer_name) || 'Desconhecido'
      raise Rotas::InvalidAssignmentError,
            "O cliente #{customer_name} precisa ter coordenadas válidas antes de entrar na rota."
    end

    def validate_seller_uid(seller_uid)
      raise Rotas::InvalidAssignmentError, 'Informe o vendedor responsável pela rota.' if seller_uid.blank?
    end

    # Sem isso, um valor inválido vira nil na atribuição e a rota é salva sem data
    def parse_due_date(due_date)
      raise Rotas::InvalidAssignmentError, 'Informe a data de vencimento da rota.' if due_date.blank?

      Rotas::BrazilianDate.parse(due_date) ||
        raise(Rotas::InvalidAssignmentError, "Data de vencimento inválida: #{due_date}. Use o formato DD/MM/AAAA.")
    end

    # Aceita inteiro ou texto numérico (JSON com aspas, formulário); nil/vazio usa o padrão
    def parse_target_completion_percent(value)
      return DEFAULT_TARGET_COMPLETION_PERCENT if value.blank?

      percent = Integer(value.to_s, 10, exception: false)
      return percent if percent&.between?(1, 100)

      raise Rotas::InvalidAssignmentError, 'A meta de conclusão deve ser um número inteiro entre 1 e 100.'
    end

    def customer_ids(customers)
      customers.map { |customer| customer_value(customer, :customer_id).to_s }
    end

    # Os clientes chegam com chaves símbolo (controller) ou texto (JSON cru)
    def customer_value(customer, key)
      customer[key] || customer[key.to_s]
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
