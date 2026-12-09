# frozen_string_literal: true

module Rotas
  # Registra check-in e check-out de uma parada, atualizando o status da parada e da rota.
  # Com qualquer Rotas::StopAttendance gravado, Rotas::Route#recorded_execution? passa a ser true
  # (a parada fica em andamento), o que ativa a trava de auditoria do Rotas::UpdateAssignment.
  class RecordAttendance
    OUTCOMES = {
      'visited' => Rotas::RouteStop::STATUS_VISITED,
      'not_visited' => Rotas::RouteStop::STATUS_NOT_VISITED,
      'awaiting_feedback' => Rotas::RouteStop::STATUS_AWAITING_FEEDBACK
    }.freeze

    Context = Struct.new(:payload, :attendance_id, :user_uid, :user_name, keyword_init: true)

    def self.call(**)
      new.call(**)
    end

    # `attendance_action` (e não `action`, palavra reservada do Rails). O schema não tem colunas de usuário no
    # atendimento: o responsável é gravado em route.last_edited_by_* no check-in.
    def call(route_id:, stop_id:, attendance_action:, attendance_id: nil, payload: {},
             current_user_uid: nil, current_user_name: nil)
      route = find_route(route_id)
      context = Context.new(
        payload: (payload || {}).to_h.with_indifferent_access, attendance_id: attendance_id,
        user_uid: current_user_uid, user_name: current_user_name
      )

      stop = route.with_lock do
        target = find_stop(route, stop_id)
        perform(route, target, attendance_action.to_s, context)
        target
      end

      stop.reload
    end

    private

    def find_route(route_id)
      Rotas::Route.find_by(id: route_id) || raise(Rotas::RouteNotFoundError, 'Rota não encontrada.')
    end

    def find_stop(route, stop_id)
      route.route_stops.find_by(id: stop_id) || raise(Rotas::StopNotFoundError, 'Parada não encontrada.')
    end

    def perform(route, stop, action, context)
      case action
      when 'check_in' then check_in(route, stop, context)
      when 'check_out' then check_out(route, stop, context)
      else raise Rotas::AttendanceError, 'Ação de atendimento inválida.'
      end
    end

    def check_in(route, stop, context)
      payload = context.payload
      if stop.stop_attendances.exists?(check_out_at: nil)
        raise Rotas::AttendanceError, 'Já existe um atendimento em andamento para esta parada.'
      end

      checked_in_at = parse_time(payload[:checked_in_at]) || Time.current
      latitude, longitude = read_coordinates(payload)
      distance = distance_from_customer(stop, latitude, longitude)

      stop.stop_attendances.create!(
        status: Rotas::StopAttendance::STATUS_IN_PROGRESS, check_in_at: checked_in_at,
        check_in_latitude: latitude, check_in_longitude: longitude, check_in_distance_meters: distance
      )
      stop.update!(status: Rotas::RouteStop::STATUS_IN_PROGRESS, check_in_at: checked_in_at, check_out_at: nil,
                   check_in_distance_meters: distance)
      start_route(route, context)
    end

    def start_route(route, context)
      if [Rotas::Route::STATUS_PLANNED, Rotas::Route::STATUS_ASSIGNED].include?(route.status)
        route.status = Rotas::Route::STATUS_IN_PROGRESS
      end
      route.last_edited_by_uid = context.user_uid if context.user_uid.present?
      route.last_edited_by_name = context.user_name if context.user_name.present?
      route.save!
    end

    def check_out(route, stop, context)
      payload = context.payload
      attendance = find_open_attendance(stop, context.attendance_id)
      outcome = parse_outcome(payload[:outcome])
      reason = payload[:non_visit_reason].presence
      if outcome == Rotas::RouteStop::STATUS_NOT_VISITED && reason.blank?
        raise Rotas::AttendanceError, 'Informe o motivo da não visita.'
      end

      checked_out_at = parse_time(payload[:checked_out_at]) || Time.current

      close_attendance(attendance, stop, payload, outcome: outcome, reason: reason, checked_out_at: checked_out_at)
      refresh_route_status(route)
    end

    def close_attendance(attendance, stop, payload, outcome:, reason:, checked_out_at:)
      latitude, longitude = read_coordinates(payload)
      distance = distance_from_customer(stop, latitude, longitude)
      notes = payload[:feedback_notes].presence

      # O modelo garante check-out >= check-in; a falha vira erro de domínio
      begin
        attendance.update!(
          status: outcome, check_out_at: checked_out_at, feedback: notes, not_visited_reason: reason,
          check_out_latitude: latitude, check_out_longitude: longitude, check_out_distance_meters: distance
        )
      rescue ActiveRecord::RecordInvalid => e
        raise Rotas::AttendanceError, e.record.errors.full_messages.to_sentence
      end
      stop.update!(
        status: outcome, check_out_at: checked_out_at, feedback: notes, not_visited_reason: reason,
        check_out_distance_meters: distance, visit_duration_seconds: attendance.visit_duration_seconds
      )
    end

    def find_open_attendance(stop, attendance_id)
      scope = stop.stop_attendances.where(check_out_at: nil)
      scope = scope.where(id: attendance_id) if attendance_id.present?

      scope.first || raise(Rotas::AttendanceError, 'Nenhum check-in em aberto encontrado para esta parada.')
    end

    def parse_outcome(outcome)
      OUTCOMES.fetch(outcome.to_s) do
        raise Rotas::AttendanceError, "Resultado do atendimento inválido. Use #{OUTCOMES.keys.join(', ')}."
      end
    end

    # Paradas resolvidas: visited e not_visited (awaiting_feedback não conta).
    # Todas resolvidas: completed se ao menos uma foi visitada, senão not_completed; do contrário segue in_progress.
    def refresh_route_status(route)
      stops = route.route_stops.reload
      open_stops = stops.reject { |stop| Rotas::RouteStop::REPORTED_STATUSES.include?(stop.status) }

      route.update!(status: open_stops.empty? ? final_status(stops) : Rotas::Route::STATUS_IN_PROGRESS)
    end

    def final_status(stops)
      visited = stops.any? { |stop| stop.status == Rotas::RouteStop::STATUS_VISITED }

      visited ? Rotas::Route::STATUS_COMPLETED : Rotas::Route::STATUS_NOT_COMPLETED
    end

    # Coordenadas são opcionais, mas, se enviadas, precisam ser válidas
    def read_coordinates(payload)
      latitude = payload[:latitude]
      longitude = payload[:longitude]
      return [nil, nil] if latitude.blank? && longitude.blank?
      return [latitude, longitude] if Rotas::HaversineDistance.valid_coordinates?(latitude, longitude)

      raise Rotas::AttendanceError, 'Coordenadas do atendimento inválidas.'
    end

    def distance_from_customer(stop, latitude, longitude)
      Rotas::HaversineDistance.call(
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
      raise Rotas::AttendanceError, 'Data/hora do atendimento inválida.'
    end
  end
end
