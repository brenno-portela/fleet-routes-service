# frozen_string_literal: true

module Rotas
  # Serializador PORO para rotas com suporte a renderização detalhada e resumida
  class RouteSerializer
    def self.render(route, detailed: false)
      new(route, detailed: detailed).to_h
    end

    def initialize(route, detailed: false)
      @route = route
      @detailed = detailed
    end

    def to_h
      base_attributes.tap do |attrs|
        attrs[:stops] = serialize_stops if @detailed
        attrs[:attendances] = serialize_attendances if @detailed
        attrs[:telemetry] = Rotas::TelemetryCalculator.for_route(@route) if @detailed
      end
    end

    private

    def base_attributes
      {
        id: @route.id,
        name: @route.name,
        seller_uid: @route.seller_uid,
        seller_name: @route.seller_name,
        seller_email: @route.seller_email,
        status: @route.status,
        due_date: Rotas::BrazilianDate.format_date(@route.due_date),
        target_completion_percent: @route.target_completion_percent,
        target_completed_stops: @route.target_completed_stops,
        state: @route.state,
        assignment_notes: @route.assignment_notes,
        estimated_distance_meters: @route.estimated_distance_meters,
        estimated_duration_seconds: @route.estimated_duration_seconds,
        created_at: @route.created_at&.iso8601,
        updated_at: @route.updated_at&.iso8601
      }.merge(progress_attributes)
    end

    # Só lê associações já carregadas (size e count com bloco), sem consulta por rota
    def progress_attributes
      {
        actual_distance_meters: @route.actual_distance_meters,
        stops_count: @route.route_stops.size,
        visited_stops_count: @route.route_stops.count { |s| s.status == Rotas::RouteStop::STATUS_VISITED },
        completion_percent: @route.completion_percent,
        recorded_execution: @route.recorded_execution?
      }
    end

    def serialize_stops
      # A associação já vem ordenada por `order`; chamar o scope .ordered refaria a consulta
      @route.route_stops.map do |stop|
        stop_attributes(stop).merge(
          attendances: stop.stop_attendances.map { |attendance| serialize_stop_attendance(attendance) }
        )
      end
    end

    def stop_attributes(stop)
      {
        id: stop.id,
        order: stop.order,
        customer_id: stop.customer_id,
        customer_name: stop.customer_name,
        cnpj_cpf: stop.cnpj_cpf,
        address: stop.address,
        city: stop.city,
        state: stop.state,
        phone: stop.phone,
        email: stop.email,
        latitude: stop.latitude,
        longitude: stop.longitude,
        status: stop.status,
        check_in_at: stop.check_in_at&.iso8601,
        check_out_at: stop.check_out_at&.iso8601,
        feedback: stop.feedback,
        not_visited_reason: stop.not_visited_reason,
        visit_duration_seconds: stop.visit_duration_seconds
      }
    end

    def serialize_attendances
      @route.stop_attendances.map do |attendance|
        {
          id: attendance.id,
          route_stop_id: attendance.route_stop_id,
          check_in_at: attendance.check_in_at&.iso8601,
          check_out_at: attendance.check_out_at&.iso8601,
          status: attendance.status,
          visit_duration_seconds: attendance.visit_duration_seconds
        }
      end
    end

    def serialize_stop_attendance(attendance)
      meters = attendance.check_in_distance_meters
      proximity = Rotas::HaversineDistance.assess_proximity(meters)

      {
        id: attendance.id,
        status: attendance.status,
        checked_in_at: attendance.check_in_at.iso8601,
        checked_out_at: attendance.check_out_at&.iso8601,
        duration_seconds: attendance.visit_duration_seconds,
        distance_from_customer_meters: meters,
        proximity_status: proximity[:status].to_s,
        proximity_label: proximity[:label]
      }
    end
  end
end
