# frozen_string_literal: true

module Api
  module V1
    # Check-in e check-out de uma parada: POST /api/v1/routes/:route_id/stops/:stop_id/attendances
    # O corpo usa `attendance_action` (e não `action`, palavra reservada do Rails).
    class StopAttendancesController < BaseController
      PAYLOAD_KEYS = %i[checked_in_at checked_out_at latitude longitude outcome non_visit_reason feedback_notes].freeze

      def create
        stop = Routes::RecordAttendance.call(
          route_id: params[:route_id],
          stop_id: params[:stop_id],
          attendance_action: params[:attendance_action],
          attendance_id: params[:attendance_id],
          payload: params.permit(*PAYLOAD_KEYS).to_h.symbolize_keys,
          current_user_uid: current_user_uid,
          current_user_name: current_user_name
        )

        render json: serialize(stop), status: :created
      end

      private

      def serialize(stop)
        {
          stop: {
            id: stop.id, status: stop.status, order: stop.order,
            customer_id: stop.customer_id, customer_name: stop.customer_name
          },
          attendances: stop.stop_attendances.map { |attendance| serialize_attendance(attendance) },
          route_status: stop.route.status
        }
      end

      def serialize_attendance(attendance)
        {
          id: attendance.id,
          status: attendance.status,
          check_in_at: attendance.check_in_at&.iso8601,
          check_out_at: attendance.check_out_at&.iso8601,
          check_in_distance_meters: attendance.check_in_distance_meters,
          check_out_distance_meters: attendance.check_out_distance_meters,
          proximity_status: Routes::HaversineDistance.assess_proximity(attendance.check_in_distance_meters)[:status],
          visit_duration_seconds: attendance.visit_duration_seconds
        }
      end
    end
  end
end
