# frozen_string_literal: true

module Rotas
  # Telemetria consolidada de uma rota (planejado x realizado, permanência x trânsito, cobertura de feedback).
  # Trabalha só em memória sobre associações já carregadas (route_stops, stop_attendances e visit_events),
  # para não gerar consultas por rota. Use via Rotas::TelemetryCalculator.for_route.
  class RouteTelemetry
    COMPLETED_ATTENDANCE_STATUSES = [Rotas::StopAttendance::STATUS_VISITED, Rotas::StopAttendance::STATUS_NOT_VISITED].freeze

    def initialize(route)
      @route = route
    end

    def to_h
      planned = @route.estimated_distance_meters.to_f.round(2)
      actual = @route.actual_distance_meters.to_f.round(2)

      { **distance_metrics(planned, actual), **duration_metrics,
        gps_samples_count: @route.visit_events.size, feedback_coverage_percent: feedback_coverage_percent }
    end

    private

    def distance_metrics(planned, actual)
      variance = Rotas::TelemetryCalculator.variance_percent(actual: actual, planned: planned)

      {
        planned_distance_meters: planned,
        actual_distance_meters: actual,
        distance_discrepancy_meters: (actual - planned).round(2),
        distance_variance_percent: variance ? variance.round(2) : 0.0
      }
    end

    def duration_metrics
      attendance = total_attendance_duration_seconds
      total = total_route_duration_seconds

      {
        estimated_duration_seconds: @route.estimated_duration_seconds.to_i,
        total_attendance_duration_seconds: attendance,
        total_route_duration_seconds: total,
        transit_duration_seconds: [total - attendance, 0].max
      }
    end

    def attendances
      @attendances ||= @route.route_stops.flat_map(&:stop_attendances)
    end

    def total_attendance_duration_seconds
      attendances.select { |attendance| COMPLETED_ATTENDANCE_STATUSES.include?(attendance.status) }
                 .sum { |attendance| attendance.visit_duration_seconds.to_i }
    end

    # Fonte única: eventos GPS quando há 2 ou mais; senão, janela dos check-ins/check-outs; senão, zero
    def total_route_duration_seconds
      events = @route.visit_events.sort_by(&:recorded_at)
      return (events.last.recorded_at - events.first.recorded_at).round if events.size >= 2

      attendance_window_seconds
    end

    def attendance_window_seconds
      closed = attendances.select { |attendance| attendance.check_in_at && attendance.check_out_at }
      return 0 if closed.empty?

      (closed.map(&:check_out_at).max - closed.map(&:check_in_at).min).round
    end

    def feedback_coverage_percent
      stops = @route.route_stops
      return 0.0 if stops.empty?

      reported = stops.count { |stop| Rotas::RouteStop::REPORTED_STATUSES.include?(stop.status) }
      (reported * 100.0 / stops.size).round(2)
    end
  end
end
