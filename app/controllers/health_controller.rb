# frozen_string_literal: true

# Healthcheck do contêiner (GET /up). Não herda de Api::V1::BaseController: não passa pela autenticação.
# No Cloud Run, usar só como startup probe (como liveness, uma queda do banco reiniciaria todas as instâncias).
class HealthController < ActionController::API
  def show
    ActiveRecord::Base.connection.execute('SELECT 1')

    render json: { status: 'ok', service: 'fleet-routes-service', timestamp: Time.current.iso8601 }, status: :ok
  rescue ActiveRecord::ActiveRecordError => e
    # O detalhe do erro vai só para o log, nunca para a resposta
    Rails.logger.error("Healthcheck falhou: #{e.class}: #{e.message}")
    render json: { status: 'error', message: 'Database unavailable' }, status: :service_unavailable
  end
end
