# frozen_string_literal: true

require 'test_helper'

class Routes::IngestVisitEventsTest < Minitest::Test
  def setup
    @route = Route.create!(name: 'Rota', seller_uid: 'seller_1', status: Route::STATUS_IN_PROGRESS)
    @stop = @route.route_stops.create!(
      customer_id: 'cust_1', customer_name: 'Cliente 1', latitude: -23.55, longitude: -46.63, order: 1
    )
  end

  def test_ingests_single_event_hash
    result = Routes::IngestVisitEvents.call(
      route_id: @route.id,
      events: event(recorded_at: '2026-12-08T10:00:00-03:00', stop_id: @stop.id, event_type: 'check_in')
    )

    assert_equal 1, result[:ingested_count]
    assert_in_delta 0.0, result[:actual_distance_meters], 0.001
    created = @route.visit_events.first
    assert_equal 'check_in', created.event_type
    assert_equal @stop, created.route_stop
    assert_equal Time.zone.parse('2026-12-08T10:00:00-03:00'), created.recorded_at
  end

  def test_ingests_batch_and_sums_chronological_distance
    # Fora de ordem de propósito: a distância deve seguir recorded_at
    events = [
      event(recorded_at: '2026-12-08T10:20:00-03:00', latitude: -23.56, longitude: -46.64),
      event(recorded_at: '2026-12-08T10:00:00-03:00', latitude: -23.55, longitude: -46.63),
      event(recorded_at: '2026-12-08T10:10:00-03:00', latitude: -23.56, longitude: -46.63)
    ]

    result = Routes::IngestVisitEvents.call(route_id: @route.id, events: events)

    assert_equal 3, result[:ingested_count]
    expected = distance(-23.55, -46.63, -23.56, -46.63) + distance(-23.56, -46.63, -23.56, -46.64)
    assert_in_delta expected, result[:actual_distance_meters], 0.01
    assert_in_delta expected, @route.reload.actual_distance_meters, 0.01
  end

  def test_distance_accumulates_across_calls
    ingest(event(recorded_at: '2026-12-08T10:00:00-03:00', latitude: -23.55, longitude: -46.63))

    result = ingest([event(recorded_at: '2026-12-08T10:05:00-03:00', latitude: -23.56, longitude: -46.63)])

    assert_equal 1, result[:ingested_count]
    assert_equal 2, @route.visit_events.count
    assert_in_delta distance(-23.55, -46.63, -23.56, -46.63), result[:actual_distance_meters], 0.01
  end

  def test_accepts_string_keys_and_stores_extra_data_as_metadata
    ingest(
      'event_type' => 'location_sample', 'recorded_at' => '2026-12-08T10:00:00-03:00',
      'latitude' => '-23.55', 'longitude' => '-46.63',
      'accuracy_meters' => 5.5, 'speed_mps' => 12.0, 'payload' => { 'battery' => 80 }
    )

    metadata = JSON.parse(@route.visit_events.first.metadata)
    assert_in_delta 5.5, metadata['accuracy_meters'], 0.001
    assert_in_delta 12.0, metadata['speed_mps'], 0.001
    assert_equal({ 'battery' => 80 }, metadata['payload'])
  end

  def test_event_without_extra_data_has_no_metadata
    ingest(event)

    assert_nil @route.visit_events.first.metadata
  end

  def test_rejects_stop_from_another_route_and_rolls_back_batch
    other = Route.create!(name: 'Outra', seller_uid: 'seller_2', status: Route::STATUS_ASSIGNED)
    foreign_stop = other.route_stops.create!(
      customer_id: 'cust_9', customer_name: 'Cliente 9', latitude: -23.5, longitude: -46.6, order: 1
    )

    assert_raises(Routes::StopNotFoundError) do
      ingest([event, event(stop_id: foreign_stop.id)])
    end

    assert_equal 0, VisitEvent.count
  end

  def test_rejects_empty_events
    assert_raises(Routes::InvalidAssignmentError) { ingest([]) }
    assert_raises(Routes::InvalidAssignmentError) { ingest(nil) }
  end

  def test_rejects_invalid_coordinates
    error = assert_raises(Routes::InvalidAssignmentError) { ingest(event(latitude: 95, longitude: -46.6)) }

    assert_includes error.message, 'Coordenadas'
    assert_equal 0, VisitEvent.count
  end

  def test_rejects_invalid_recorded_at
    assert_raises(Routes::InvalidAssignmentError) { ingest(event(recorded_at: 'ontem')) }
  end

  def test_event_without_coordinates_or_type_is_invalid
    assert_raises(ActiveRecord::RecordInvalid) { ingest(event(latitude: nil, longitude: nil)) }
    assert_raises(ActiveRecord::RecordInvalid) { ingest(event(event_type: 'desconhecido')) }
    assert_equal 0, VisitEvent.count
  end

  def test_route_not_found
    assert_raises(Routes::RouteNotFoundError) { Routes::IngestVisitEvents.call(route_id: 0, events: event) }
  end

  private

  def ingest(events)
    Routes::IngestVisitEvents.call(route_id: @route.id, events: events)
  end

  def event(**overrides)
    {
      event_type: 'location_sample', recorded_at: '2026-12-08T10:00:00-03:00',
      latitude: -23.55, longitude: -46.63
    }.merge(overrides)
  end

  def distance(lat1, lng1, lat2, lng2)
    Routes::HaversineDistance.call(origin_lat: lat1, origin_lng: lng1, target_lat: lat2, target_lng: lng2)
  end
end
