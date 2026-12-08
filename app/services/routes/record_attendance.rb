# frozen_string_literal: true

module Routes
  # Registra check-in e check-out de uma parada, atualizando o status da parada e da rota.
  # Com qualquer StopAttendance gravado, Route#recorded_execution? passa a ser true
  # (a parada fica em andamento), o que ativa a trava de auditoria do Routes::UpdateAssignment.
  class RecordAttendance
    OUTCOMES = {
      'visited' => RouteStop::STATUS_VISITED,
      'not_visited' => RouteStop::STATUS_NOT_VISITED,
      'awaiting_feedback' => RouteStop::STATUS_AWAITING_FEEDBACK
    }.freeze

    def self.call(**)
      new.call(**)
    end

    # O schema não tem colunas para o usuário no atendimento; current_user_* é aceito e ignorado.
    def call(route_id:, stop_id:, action:, payload: {}, **_user_context)
      route = find_route(route_id)
      payload = (payload || {}).to_h.with_indifferent_access

      stop = route.with_lock do
        target = find_stop(route, stop_id)
        perform(route, target, action.to_s, payload)
        target
      end

      stop.reload
    end

    private

    def find_route(route_id)
      Route.find_by(id: route_id) || raise(Routes::RouteNotFoundError, 'Rota não encontrada.')
    end

    def find_stop(route, stop_id)
      route.route_stops.find_by(id: stop_id) || raise(Routes::StopNotFoundError, 'Parada não encontrada.')
    end

    def perform(route, stop, action, payload)
      case action
      when 'check_in' then check_in(route, stop, payload)
      when 'check_out' then check_out(route, stop, payload)
      else raise Routes::AttendanceError, 'Ação de atendimento inválida.'
      end
    end

    def check_in(route, stop, payload)
      if stop.stop_attendances.exists?(check_out_at: nil)
        raise Routes::AttendanceError, 'Já existe um atendimento em andamento para esta parada.'
      end

      checked_in_at = parse_time(payload[:checked_in_at]) || Time.current
      latitude, longitude = read_coordinates(payload)
      distance = distance_from_customer(stop, latitude, longitude)

      stop.stop_attendances.create!(
        status: StopAttendance::STATUS_IN_PROGRESS, check_in_at: checked_in_at,
        check_in_latitude: latitude, check_in_longitude: longitude, check_in_distance_meters: distance
      )
      stop.update!(status: RouteStop::STATUS_IN_PROGRESS, check_in_at: checked_in_at, check_out_at: nil,
                   check_in_distance_meters: distance)
      start_route(route)
    end

    def start_route(route)
      return unless [Route::STATUS_PLANNED, Route::STATUS_ASSIGNED].include?(route.status)

      route.update!(status: Route::STATUS_IN_PROGRESS)
    end

    def check_out(route, stop, payload)
      attendance = find_open_attendance(stop, payload[:attendance_id])
      outcome = parse_outcome(payload[:outcome])
      reason = payload[:non_visit_reason].presence
      if outcome == RouteStop::STATUS_NOT_VISITED && reason.blank?
        raise Routes::AttendanceError, 'Informe o motivo da não visita.'
      end

      checked_out_at = parse_time(payload[:checked_out_at]) || Time.current
      if checked_out_at < attendance.check_in_at
        raise Routes::AttendanceError, 'O check-out não pode ser anterior ao check-in.'
      end

      close_attendance(attendance, stop, payload, outcome: outcome, reason: reason, checked_out_at: checked_out_at)
      refresh_route_status(route)
    end

    def close_attendance(attendance, stop, payload, outcome:, reason:, checked_out_at:)
      latitude, longitude = read_coordinates(payload)
      distance = distance_from_customer(stop, latitude, longitude)
      notes = payload[:feedback_notes].presence

      attendance.update!(
        status: outcome, check_out_at: checked_out_at, feedback: notes, not_visited_reason: reason,
        check_out_latitude: latitude, check_out_longitude: longitude, check_out_distance_meters: distance
      )
      stop.update!(
        status: outcome, check_out_at: checked_out_at, feedback: notes, not_visited_reason: reason,
        check_out_distance_meters: distance, visit_duration_seconds: attendance.visit_duration_seconds
      )
    end

    def find_open_attendance(stop, attendance_id)
      scope = stop.stop_attendances.where(check_out_at: nil)
      scope = scope.where(id: attendance_id) if attendance_id.present?

      scope.first || raise(Routes::AttendanceError, 'Nenhum check-in em aberto encontrado para esta parada.')
    end

    def parse_outcome(outcome)
      OUTCOMES.fetch(outcome.to_s) do
        raise Routes::AttendanceError, "Resultado do atendimento inválido. Use #{OUTCOMES.keys.join(', ')}."
      end
    end

    # Rota concluída quando nenhuma parada está em aberto; atinge a meta => completed, senão not_completed
    def refresh_route_status(route)
      stops = route.route_stops.reload
      open_stops = stops.reject { |stop| RouteStop::REPORTED_STATUSES.include?(stop.status) }

      route.update!(status: open_stops.empty? ? final_status(route, stops) : Route::STATUS_IN_PROGRESS)
    end

    def final_status(route, stops)
      visited = stops.count { |stop| stop.status == RouteStop::STATUS_VISITED }

      visited >= route.target_completed_stops.to_i ? Route::STATUS_COMPLETED : Route::STATUS_NOT_COMPLETED
    end

    # Coordenadas são opcionais, mas, se enviadas, precisam ser válidas
    def read_coordinates(payload)
      latitude = payload[:latitude]
      longitude = payload[:longitude]
      return [nil, nil] if latitude.blank? && longitude.blank?
      return [latitude, longitude] if Routes::HaversineDistance.valid_coordinates?(latitude, longitude)

      raise Routes::AttendanceError, 'Coordenadas do atendimento inválidas.'
    end

    def distance_from_customer(stop, latitude, longitude)
      Routes::HaversineDistance.call(
        origin_lat: latitude, origin_lng: longitude, target_lat: stop.latitude, target_lng: stop.longitude
      )
    end

    def parse_time(value)
      return nil if value.blank?
      return value if value.is_a?(Time)

      Time.zone.parse(value.to_s) || invalid_time!
    rescue ArgumentError
      invalid_time!
    end

    def invalid_time!
      raise Routes::AttendanceError, 'Data/hora do atendimento inválida.'
    end
  end
end
