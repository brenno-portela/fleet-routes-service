# frozen_string_literal: true

module Api
  module V1
    # Ingestão de eventos GPS/visita: POST /api/v1/routes/:route_id/visit_events
    # Aceita { event: {...} } ou { events: [{...}, ...] } (sincronização offline em lote).
    class VisitEventsController < BaseController
      EVENT_ATTRIBUTES = %i[stop_id event_type recorded_at latitude longitude accuracy_meters speed_mps metadata].freeze

      def create
        result = Routes::IngestVisitEvents.call(route_id: params[:route_id], events: events_param)

        render json: { success: true, **result }, status: :created
      end

      private

      def events_param
        if params.key?(:events)
          params.require(:events).map { |event| permit_event(event) }
        else
          permit_event(params.require(:event))
        end
      end

      def permit_event(event)
        event.permit(*EVENT_ATTRIBUTES, metadata: {}).to_h.deep_symbolize_keys
      end
    end
  end
end
