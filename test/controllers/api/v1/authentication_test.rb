# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class Api::V1::AuthenticationTest < ActionDispatch::IntegrationTest
  TOKEN = 'token-de-servico-para-teste'
  UNAUTHORIZED = 'Não autorizado. Token de autenticação inválido ou ausente.'

  def setup
    @original_token = ENV.fetch('SERVICE_API_TOKEN', nil)
    ENV['SERVICE_API_TOKEN'] = TOKEN
  end

  def teardown
    if @original_token.nil?
      ENV.delete('SERVICE_API_TOKEN')
    else
      ENV['SERVICE_API_TOKEN'] = @original_token
    end
  end

  def test_request_without_authorization_header_returns_401
    get '/api/v1/routes'

    assert_response :unauthorized
    assert_equal UNAUTHORIZED, JSON.parse(response.body)['error']
  end

  def test_wrong_token_returns_401
    get '/api/v1/routes', headers: bearer('outro-token')

    assert_response :unauthorized
  end

  def test_token_with_different_length_returns_401
    get '/api/v1/routes', headers: bearer("#{TOKEN}-extra")

    assert_response :unauthorized
  end

  def test_non_bearer_scheme_returns_401
    get '/api/v1/routes', headers: { 'Authorization' => "Basic #{TOKEN}" }

    assert_response :unauthorized
  end

  def test_empty_bearer_token_returns_401
    get '/api/v1/routes', headers: { 'Authorization' => 'Bearer ' }

    assert_response :unauthorized
  end

  def test_correct_token_returns_200
    get '/api/v1/routes', headers: bearer(TOKEN)

    assert_response :ok
  end

  def test_bearer_scheme_is_case_insensitive
    get '/api/v1/routes', headers: { 'Authorization' => "bearer #{TOKEN}" }

    assert_response :ok
  end

  def test_all_api_endpoints_are_protected
    get '/api/v1/routes/report'
    assert_response :unauthorized

    post '/api/v1/routes', params: { route: { name: 'x' } }, as: :json
    assert_response :unauthorized

    delete '/api/v1/routes/1'
    assert_response :unauthorized
  end

  def test_user_headers_reach_the_audit_record
    params = {
      route: {
        seller_uid: 'seller_1', due_date: '20/12/2026',
        customers: [{ customer_id: 'c1', customer_name: 'Cliente 1', latitude: -23.55, longitude: -46.63 }]
      }
    }

    post '/api/v1/routes', params: params, as: :json,
                           headers: bearer(TOKEN).merge('X-User-UID' => 'admin_7', 'X-User-Name' => 'Maria Admin')

    assert_response :created
    route = Rotas::Route.find(JSON.parse(response.body)['id'])
    assert_equal 'admin_7', route.created_by_uid
    assert_equal 'Maria Admin', route.created_by_name
  end

  def test_missing_user_headers_default_to_anonymous
    params = {
      route: {
        seller_uid: 'seller_1', due_date: '20/12/2026',
        customers: [{ customer_id: 'c1', customer_name: 'Cliente 1', latitude: -23.55, longitude: -46.63 }]
      }
    }

    post '/api/v1/routes', params: params, as: :json, headers: bearer(TOKEN)

    route = Rotas::Route.find(JSON.parse(response.body)['id'])
    assert_equal 'anonymous', route.created_by_uid
    assert_equal 'Unknown', route.created_by_name
  end

  def test_without_configured_token_the_test_environment_allows_requests
    ENV.delete('SERVICE_API_TOKEN')

    get '/api/v1/routes'

    assert_response :ok
  end

  def test_without_configured_token_outside_test_fails_closed
    ENV.delete('SERVICE_API_TOKEN')

    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new('production')) do
      get '/api/v1/routes'
      assert_response :unauthorized

      get '/api/v1/routes', headers: bearer(TOKEN)
      assert_response :unauthorized
    end
  end

  def test_blank_configured_token_is_treated_as_missing
    ENV['SERVICE_API_TOKEN'] = ''

    Rails.stub(:env, ActiveSupport::EnvironmentInquirer.new('production')) do
      get '/api/v1/routes'
      assert_response :unauthorized
    end
  end

  private

  def bearer(token)
    { 'Authorization' => "Bearer #{token}" }
  end
end
