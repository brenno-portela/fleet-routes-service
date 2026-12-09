# frozen_string_literal: true

module Api
  module V1
    # Controller para endpoints CRUD de rotas
    class RoutesController < BaseController
      # route_stops: :stop_attendances preenche route_stop.stop_attendances (usado por Rotas::RouteStop#recorded_execution?
      # e pelo serializer); o :stop_attendances da rota é a associação through, usada no detalhe
      DETAIL_PRELOADS = [:visit_events, :stop_attendances, { route_stops: :stop_attendances }].freeze

      def index
        limit = params.fetch(:limit, 50).to_i.clamp(1, 200)
        filters = build_filter_params

        # Os scopes ignoram filtros vazios, então podem ser encadeados sem condicionais
        routes = Rotas::Route.includes(*DETAIL_PRELOADS)
                             .recent(limit)
                             .by_status(filters[:status])
                             .by_seller(filters[:seller_uid])
                             .by_state(filters[:state])
                             .due_date_between(filters[:date_from], filters[:date_to])
                             .search(filters[:search])

        serialized = routes.map { |route| Rotas::RouteSerializer.render(route, detailed: false) }
        render json: serialized, status: :ok
      end

      def show
        route = Rotas::Route.includes(*DETAIL_PRELOADS).find(params[:id])
        serialized = Rotas::RouteSerializer.render(route, detailed: true)
        render json: serialized, status: :ok
      end

      def create
        route = Rotas::CreateRoute.call(
          **build_create_params,
          current_user_uid: current_user_uid,
          current_user_name: current_user_name
        )

        render json: Rotas::RouteSerializer.render(route, detailed: true), status: :created
      end

      def update
        route = Rotas::Route.find(params[:id])
        update_params = build_update_params

        Rotas::UpdateAssignment.call(
          route: route,
          seller_uid: update_params[:seller_uid],
          seller_name: update_params[:seller_name],
          seller_email: update_params[:seller_email],
          due_date: update_params[:due_date],
          name: update_params[:name],
          target_completion_percent: update_params[:target_completion_percent],
          notes: update_params[:notes],
          customers: update_params[:customers] || [],
          estimate: update_params[:estimate],
          current_user_uid: current_user_uid,
          current_user_name: current_user_name
        )

        serialized = Rotas::RouteSerializer.render(route.reload, detailed: true)
        render json: serialized, status: :ok
      end

      def destroy
        route = Rotas::Route.find(params[:id])
        Rotas::DeleteRoute.call(route)

        render json: { success: true, message: 'Rota excluída com sucesso.' }, status: :ok
      end

      private

      def build_filter_params
        params.permit(:status, :seller_uid, :state, :date_from, :date_to, :search).to_h.symbolize_keys
      end

      def build_create_params
        params.require(:route).permit(
          :name, :seller_uid, :seller_name, :seller_email, :due_date,
          :target_completion_percent, :notes, :route_type, :external_id,
          customers: %i[customer_id customer_name latitude longitude address phone email],
          estimate: %i[distance_meters duration_seconds]
        ).to_h.deep_symbolize_keys
      end

      def build_update_params
        params.require(:route).permit(
          :name, :seller_uid, :seller_name, :seller_email, :due_date,
          :target_completion_percent, :notes,
          customers: %i[customer_id customer_name latitude longitude address phone email],
          estimate: %i[distance_meters duration_seconds]
        ).to_h.deep_symbolize_keys
      end
    end
  end
end
