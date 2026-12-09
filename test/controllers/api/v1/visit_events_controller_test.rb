# frozen_string_literal: true

require 'test_helper'

class Api::V1::VisitEventsControllerTest < ActionDispatch::IntegrationTest
  def setup
    @route = Rotas::Route.create!(name: 'Rota Teste', seller_uid: 'seller_1', status: Rotas::Route::STATUS_IN_PROGRESS)
    @stop = @route.route_stops.create!(
      customer_id: 'cust_1', customer_name: 'Cliente 1', latitude: -23.55, longitude: -46.63, order: 1
    )
  end

  def test_creates_single_event
    post_events(
      event: event(stop_id: @stop.id, event_type: 'check_in', accuracy_meters: 4.5, speed_mps: 1.2,
                   metadata: { battery: 80 })
    )

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal true, json['success']
    assert_equal 1, json['ingested_count']
    assert_in_delta 0.0, json['actual_distance_meters'], 0.001
    created = @route.visit_events.first
    assert_equal @stop, created.route_stop
    assert_in_delta 4.5, created.accuracy_meters, 0.001
    assert_in_delta 1.2, created.speed_mps, 0.001
    assert_equal({ 'battery' => 80 }, JSON.parse(created.metadata))
  end

  def test_creates_batch_of_events_and_returns_actual_distance
    post_events(
      events: [
        event(recorded_at: '2026-12-08T10:10:00-03:00', latitude: -23.56, longitude: -46.63),
        event(recorded_at: '2026-12-08T10:00:00-03:00', latitude: -23.55, longitude: -46.63)
      ]
    )

    assert_response :created
    json = JSON.parse(response.body)
    assert_equal 2, json['ingested_count']
    assert_in_delta 1_111.95, json['actual_distance_meters'], 1.0
    assert_equal 2, @route.visit_events.count
  end

  def test_unknown_route_returns_404
    post '/api/v1/routes/0/visit_events', params: { event: event }, as: :json

    assert_response :not_found
    assert_not_nil JSON.parse(response.body)['error']
  end

  def test_stop_from_another_route_returns_404_and_persists_nothing
    other = Rotas::Route.create!(name: 'Outra', seller_uid: 'seller_2', status: Rotas::Route::STATUS_ASSIGNED)
    foreign = other.route_stops.create!(
      customer_id: 'cust_9', customer_name: 'Cliente 9', latitude: -23.5, longitude: -46.6, order: 1
    )

    post_events(events: [event, event(stop_id: foreign.id)])

    assert_response :not_found
    assert_equal 0, Rotas::VisitEvent.count
  end

  def test_invalid_coordinates_return_422
    post_events(event: event(latitude: 123, longitude: -46.63))

    assert_response :unprocessable_entity
    assert_includes JSON.parse(response.body)['error'], 'coordenadas válidas'
  end

  def test_invalid_event_type_returns_422
    post_events(event: event(event_type: 'desconhecido'))

    assert_response :unprocessable_entity
    assert_not_nil JSON.parse(response.body)['error']
  end

  def test_event_without_coordinates_returns_422
    post_events(event: event(event_type: 'route_started', latitude: nil, longitude: nil))

    assert_response :unprocessable_entity
    assert_equal 0, Rotas::VisitEvent.count
  end

  def test_persists_actual_distance_on_the_route
    post_events(events: [event, event(recorded_at: '2026-12-08T10:10:00-03:00', latitude: -23.56)])

    assert_response :created
    assert_in_delta 1_111.95, @route.reload.actual_distance_meters, 1.0
  end

  def test_missing_event_params_returns_400
    post_events({})

    assert_response :bad_request
  end

  private

  def post_events(params)
    post "/api/v1/routes/#{@route.id}/visit_events", params: params, as: :json
  end

  def event(**overrides)
    {
      event_type: 'location_sample', recorded_at: '2026-12-08T10:00:00-03:00',
      latitude: -23.55, longitude: -46.63
    }.merge(overrides)
  end
end
