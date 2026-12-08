# frozen_string_literal: true

module Api
  module V1
    # Controller base com error handling unificado para a API REST
    class BaseController < ActionController::API
      UNAUTHORIZED_MESSAGE = 'Não autorizado. Token de autenticação inválido ou ausente.'

      before_action :authenticate_service_request!

      rescue_from ActiveRecord::RecordNotFound, with: :handle_record_not_found
      rescue_from ActiveRecord::RecordInvalid, with: :handle_record_invalid
      rescue_from Routes::RouteNotFoundError, with: :handle_route_not_found
      rescue_from Routes::StopNotFoundError, with: :handle_stop_not_found
      rescue_from Routes::AttendanceError, with: :handle_attendance_error
      rescue_from Routes::InvalidAssignmentError, with: :handle_invalid_assignment
      rescue_from Routes::AuditedRouteModificationError, with: :handle_audited_route_modification
      rescue_from ActionController::ParameterMissing, with: :handle_parameter_missing
      rescue_from Routes::InvalidFilterError, with: :handle_invalid_filter

      protected

      def current_user_uid
        @current_user_uid ||= request.headers['X-User-UID'] || 'anonymous'
      end

      def current_user_name
        @current_user_name ||= request.headers['X-User-Name'] || 'Unknown'
      end

      private

      # Autenticação serviço a serviço: o gateway envia `Authorization: Bearer <SERVICE_API_TOKEN>`.
      # Sem token configurado, só o ambiente de teste libera; nos demais a API falha fechada (401).
      # X-User-UID e X-User-Name só são confiáveis atrás do gateway (Cloud Run privado).
      def authenticate_service_request!
        expected = ENV['SERVICE_API_TOKEN'].presence
        return if expected.nil? && Rails.env.test?
        return if expected && valid_service_token?(expected)

        render json: { error: UNAUTHORIZED_MESSAGE }, status: :unauthorized
      end

      # Compara os hashes SHA-256: não vaza o tamanho do token e aceita tamanhos diferentes
      def valid_service_token?(expected)
        provided = request.authorization.to_s[/\ABearer (.+)\z/i, 1]
        return false if provided.blank?

        ActiveSupport::SecurityUtils.secure_compare(Digest::SHA256.hexdigest(provided),
                                                    Digest::SHA256.hexdigest(expected))
      end

      def handle_record_not_found(_exception)
        render json: { error: 'Rota não encontrada.' }, status: :not_found
      end

      def handle_record_invalid(exception)
        render json: { error: exception.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
      end

      def handle_route_not_found(exception)
        render json: { error: exception.message }, status: :not_found
      end

      def handle_stop_not_found(exception)
        render json: { error: exception.message }, status: :not_found
      end

      def handle_attendance_error(exception)
        render json: { error: exception.message }, status: :unprocessable_entity
      end

      def handle_invalid_assignment(exception)
        render json: { error: exception.message }, status: :unprocessable_entity
      end

      def handle_audited_route_modification(exception)
        render json: { error: exception.message }, status: :unprocessable_entity
      end

      def handle_parameter_missing(exception)
        render json: { error: "Parâmetro obrigatório ausente ou vazio: #{exception.param}." }, status: :bad_request
      end

      def handle_invalid_filter(exception)
        render json: { error: exception.message }, status: :bad_request
      end
    end
  end
end
