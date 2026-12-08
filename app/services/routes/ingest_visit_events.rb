# frozen_string_literal: true

module Routes
  # Ingestão de eventos GPS/visita (um evento ou lote offline) em uma única transação:
  # se qualquer evento for inválido, nenhum é gravado.
  class IngestVisitEvents
    def self.call(**)
      new.call(**)
    end

    def call(route_id:, events:)
      route = Route.find_by(id: route_id) || raise(Routes::RouteNotFoundError, 'Rota não encontrada.')
      list = normalize(events)

      route.with_lock do
        created = list.map { |event| create_event(route, event) }

        { ingested_count: created.size, actual_distance_meters: actual_distance(route) }
      end
    end

    private

    def normalize(events)
      list = events.is_a?(Hash) ? [events] : Array(events)
      raise Routes::InvalidAssignmentError, 'Informe ao menos um evento de visita.' if list.empty?

      list.map { |event| event.to_h.with_indifferent_access }
    end

    def create_event(route, event)
      stop = resolve_stop(route, event[:stop_id])
      validate_coordinates(event)

      route.visit_events.create!(
        route_stop: stop, event_type: event[:event_type], recorded_at: parse_time(event[:recorded_at]),
        latitude: event[:latitude], longitude: event[:longitude], metadata: metadata(event)
      )
    end

    def resolve_stop(route, stop_id)
      return nil if stop_id.blank?

      route.route_stops.find_by(id: stop_id) ||
        raise(Routes::StopNotFoundError, 'Parada não encontrada nesta rota.')
    end

    # Coordenadas ausentes caem na validação do modelo; se presentes, precisam ser válidas
    def validate_coordinates(event)
      return if event[:latitude].blank? && event[:longitude].blank?
      return if Routes::HaversineDistance.valid_coordinates?(event[:latitude], event[:longitude])

      raise Routes::InvalidAssignmentError, 'Coordenadas do evento inválidas.'
    end

    # O schema guarda dados extras do evento em `metadata` (texto JSON)
    def metadata(event)
      data = event.slice(:accuracy_meters, :speed_mps, :payload).compact_blank
      data.empty? ? nil : data.to_json
    end

    # O trajeto real é derivado dos eventos (Route#actual_distance_meters): sem coluna para persistir
    def actual_distance(route)
      route.visit_events.reload
      route.actual_distance_meters.round(2)
    end

    def parse_time(value)
      return nil if value.blank?
      return value if value.is_a?(Time)

      Time.zone.parse(value.to_s) || invalid_time!
    rescue ArgumentError
      invalid_time!
    end

    def invalid_time!
      raise Routes::InvalidAssignmentError, 'Data/hora do evento inválida.'
    end
  end
end
