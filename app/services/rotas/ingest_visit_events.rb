# frozen_string_literal: true

module Rotas
  # Ingestão de eventos GPS/visita (um evento ou lote offline) em uma única transação:
  # se qualquer evento for inválido, nenhum é gravado.
  class IngestVisitEvents
    def self.call(**)
      new.call(**)
    end

    def call(route_id:, events:)
      route = Rotas::Route.find_by(id: route_id) || raise(Rotas::RouteNotFoundError, 'Rota não encontrada.')
      list = normalize(events)

      route.with_lock do
        created = list.map { |event| create_event(route, event) }

        { ingested_count: created.size, actual_distance_meters: persist_actual_distance(route) }
      end
    end

    private

    def normalize(events)
      list = events.is_a?(Hash) ? [events] : Array(events)
      raise Rotas::InvalidAssignmentError, 'Informe ao menos um evento de visita.' if list.empty?

      list.map do |event|
        raise Rotas::InvalidAssignmentError, 'Evento de visita inválido.' unless event.respond_to?(:to_h)

        event.to_h.with_indifferent_access
      end
    end

    def create_event(route, event)
      stop = resolve_stop(route, event[:stop_id])
      validate_event(event)

      route.visit_events.create!(
        route_stop: stop, event_type: event[:event_type], recorded_at: parse_time(event[:recorded_at]),
        latitude: event[:latitude], longitude: event[:longitude],
        accuracy_meters: event[:accuracy_meters].presence, speed_mps: event[:speed_mps].presence,
        metadata: metadata(event[:metadata])
      )
    end

    def resolve_stop(route, stop_id)
      return nil if stop_id.blank?

      route.route_stops.find_by(id: stop_id) ||
        raise(Rotas::StopNotFoundError, 'Parada não encontrada nesta rota.')
    end

    def validate_event(event)
      unless Rotas::VisitEvent::EVENT_TYPES.include?(event[:event_type].to_s)
        raise Rotas::InvalidAssignmentError, "Tipo de evento inválido: #{event[:event_type]}."
      end
      raise Rotas::InvalidAssignmentError, 'Informe recorded_at do evento.' if event[:recorded_at].blank?
      return if Rotas::HaversineDistance.valid_coordinates?(event[:latitude], event[:longitude])

      raise Rotas::InvalidAssignmentError, 'Todo evento precisa de coordenadas válidas.'
    end

    # metadata é texto no schema: Hash vira JSON, texto passa direto
    def metadata(value)
      return nil if value.blank?

      value.is_a?(String) ? value : value.to_json
    end

    # A coluna guarda o trajeto real; é sempre recalculada sobre todos os eventos, por recorded_at
    def persist_actual_distance(route)
      route.visit_events.reload
      meters = route.recalculate_actual_distance_meters.round(2)
      route.update!(actual_distance_meters: meters)
      meters
    end

    def parse_time(value)
      return value if value.is_a?(Time)

      Time.zone.parse(value.to_s) || invalid_time!
    rescue ArgumentError
      invalid_time!
    end

    def invalid_time!
      raise Rotas::InvalidAssignmentError, 'Data/hora do evento inválida.'
    end
  end
end
