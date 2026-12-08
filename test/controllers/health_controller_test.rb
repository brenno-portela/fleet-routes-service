# frozen_string_literal: true

require 'test_helper'
require 'minitest/mock'

class HealthControllerTest < ActionDispatch::IntegrationTest
  def teardown
    ENV.delete('SERVICE_API_TOKEN')
  end

  def test_up_returns_ok_without_token
    get '/up'

    assert_response :ok
    json = JSON.parse(response.body)
    assert_equal 'ok', json['status']
    assert_equal 'fleet-routes-service', json['service']
    assert_not_nil Time.iso8601(json['timestamp'])
  end

  def test_up_does_not_require_authentication_even_when_a_token_is_configured
    ENV['SERVICE_API_TOKEN'] = 'segredo-de-teste'

    get '/up'

    assert_response :ok
  end

  def test_up_returns_503_when_the_database_connection_fails
    failing = ->(*) { raise ActiveRecord::ConnectionNotEstablished, 'detalhe interno sensível' }

    ActiveRecord::Base.stub(:connection, failing) { get '/up' }

    assert_response :service_unavailable
    json = JSON.parse(response.body)
    assert_equal({ 'status' => 'error', 'message' => 'Database unavailable' }, json)
    refute_includes response.body, 'sensível'
  end

  def test_up_returns_503_for_any_active_record_error
    failing = ->(*) { raise ActiveRecord::StatementInvalid, 'boom' }

    ActiveRecord::Base.stub(:connection, failing) { get '/up' }

    assert_response :service_unavailable
  end
end
