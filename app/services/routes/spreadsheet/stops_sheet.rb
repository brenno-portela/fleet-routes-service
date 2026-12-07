# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Aba "Paradas e Clientes": uma linha por parada, com o último atendimento e a auditoria de GPS.
    class StopsSheet < BaseSheet
      SHEET_NAME = 'Paradas e Clientes'
      HEADERS = [
        'ID Rota', 'Nome Rota', 'Vendedor', 'Ordem', 'ID Cliente', 'Nome Cliente',
        'CNPJ/CPF', 'Cidade', 'UF', 'Check-in', 'Checkout', 'Duração Atendimento',
        'Status', 'Motivo Não Visita', 'Feedback', 'Distância do Cliente (Auditoria GPS)'
      ].freeze
      COLUMN_WIDTHS = [10, 20, 15, 8, 12, 20, 15, 15, 6, 18, 18, 18, 15, 15, 20, 20].freeze

      private

      def build(sheet)
        header_row(sheet, HEADERS)

        report[:routes].each do |route|
          # Sem `.ordered`: a associação já vem ordenada e encadear scope descartaria o preload (1 query por parada)
          route.route_stops.each { |stop| sheet.add_row row_for(route, stop) }
        end

        sheet.column_widths(*COLUMN_WIDTHS)
      end

      def row_for(route, stop)
        [
          route.id, route.name, route.seller_name, stop.order, stop.customer_id, stop.customer_name,
          stop.cnpj_cpf, stop.city, stop.state
        ] +
          visit_columns(stop.latest_attendance) +
          [stop.status, stop.not_visited_reason, stop.feedback, audit_distance(stop)]
      end

      def visit_columns(attendance)
        [
          format_time(attendance&.check_in_at),
          format_time(attendance&.check_out_at),
          visit_duration(attendance)
        ]
      end

      def visit_duration(attendance)
        seconds = attendance&.visit_duration_seconds
        seconds ? format_duration(seconds) : '-'
      end

      def audit_distance(stop)
        meters = stop.check_in_distance_meters
        meters ? meters.round(2).to_s : '-'
      end
    end
  end
end
