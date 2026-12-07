# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Aba "Rotas": uma linha por rota, com progresso, distâncias e observações.
    class RoutesSheet < BaseSheet
      SHEET_NAME = 'Rotas'
      HEADERS = [
        'ID', 'Nome da Rota', 'Vendedor', 'Estado', 'Prazo', 'Status',
        'Meta (%)', 'Conclusão (%)', 'Total Paradas', 'Paradas Visitadas',
        'Distância Planejada (km)', 'Distância Percorrida (km)', 'Variância GPS (%)',
        'Duração em Rota', 'Observações'
      ].freeze
      COLUMN_WIDTHS = [8, 20, 15, 8, 12, 15, 10, 12, 12, 15, 18, 18, 15, 15, 30].freeze

      private

      def build(sheet)
        header_row(sheet, HEADERS)
        report[:routes].each { |route| sheet.add_row row_for(route) }
        sheet.column_widths(*COLUMN_WIDTHS)
      end

      def row_for(route)
        stops = route.route_stops
        visited = stops.count { |stop| stop.status == RouteStop::STATUS_VISITED }
        total = stops.count
        actual = route.actual_distance_meters

        identity_columns(route) +
          progress_columns(route, visited, total) +
          distance_columns(route, actual) +
          [duration_column(stops), route.assignment_notes]
      end

      def identity_columns(route)
        [
          route.id, route.name, route.seller_name, route.state, format_date(route.due_date),
          route.status, route.target_completion_percent
        ]
      end

      def progress_columns(route, visited, total)
        [percentage(visited, total), total, visited]
      end

      def distance_columns(route, actual)
        variance = Routes::TelemetryCalculator.variance_percent(
          actual: actual, planned: route.estimated_distance_meters
        )

        [
          format_distance(route.estimated_distance_meters),
          format_distance(actual),
          variance ? variance.round(2) : '-'
        ]
      end

      def duration_column(stops)
        format_duration(stops.flat_map(&:stop_attendances).filter_map(&:visit_duration_seconds).sum)
      end
    end
  end
end
