# frozen_string_literal: true

module Api
  module V1
    # Check-in e check-out de uma parada: POST /api/v1/routes/:route_id/stops/:stop_id/attendances
    class StopAttendancesController < BaseController
      def create
        stop = Routes::RecordAttendance.call(
          route_id: params[:route_id],
          stop_id: params[:stop_id],
          action: attendance_action,
          payload: attendance_payload,
          current_user_uid: current_user_uid,
          current_user_name: current_user_name
        )

        render json: serialize_stop(stop), status: :created
      end

      private

      # `params[:action]` é sempre a action do controller (create): a ação do atendimento vem do corpo
      def attendance_action
        request.request_parameters['action']
      end

      def attendance_payload
        params.permit(
          :attendance_id, :checked_in_at, :checked_out_at, :latitude, :longitude,
          :outcome, :non_visit_reason, :feedback_notes
        ).to_h.symbolize_keys
      end

      def serialize_stop(stop)
        {
          id: stop.id,
          route_id: stop.route_id,
          route_status: stop.route.status,
          order: stop.order,
          customer_id: stop.customer_id,
          customer_name: stop.customer_name,
          status: stop.status,
          check_in_at: stop.check_in_at&.iso8601,
          check_out_at: stop.check_out_at&.iso8601,
          feedback: stop.feedback,
          not_visited_reason: stop.not_visited_reason,
          visit_duration_seconds: stop.visit_duration_seconds,
          attendances: stop.stop_attendances.map { |attendance| serialize_attendance(attendance) }
        }
      end

      def serialize_attendance(attendance)
        distance = attendance.check_in_distance_meters

        {
          id: attendance.id,
          status: attendance.status,
          check_in_at: attendance.check_in_at&.iso8601,
          check_out_at: attendance.check_out_at&.iso8601,
          check_in_distance_meters: distance,
          proximity_status: Routes::HaversineDistance.assess_proximity(distance)[:status].to_s,
          feedback: attendance.feedback,
          not_visited_reason: attendance.not_visited_reason,
          visit_duration_seconds: attendance.visit_duration_seconds
        }
      end
    end
  end
end
