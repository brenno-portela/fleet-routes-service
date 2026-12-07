# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Aba "Desempenho Vendedores": uma linha por vendedor, com taxas de conclusão e de visita.
    class SellersSheet < BaseSheet
      SHEET_NAME = 'Desempenho Vendedores'
      HEADERS = [
        'Vendedor', 'Total de Rotas', 'Rotas Concluídas', 'Taxa Conclusão Rotas (%)',
        'Total Paradas', 'Paradas Visitadas', 'Eficácia Visitas (%)', 'Tempo Médio por Visita'
      ].freeze
      COLUMN_WIDTHS = [20, 15, 15, 22, 15, 18, 18, 20].freeze

      private

      def build(sheet)
        header_row(sheet, HEADERS)
        report[:sellers].each { |seller| sheet.add_row row_for(seller) }
        sheet.column_widths(*COLUMN_WIDTHS)
      end

      def row_for(seller)
        [
          seller[:seller_name],
          seller[:route_count],
          seller[:completed_route_count],
          percentage(seller[:completed_route_count], seller[:route_count]),
          seller[:total_stops],
          seller[:visited_stops],
          percentage(seller[:visited_stops], seller[:total_stops]),
          format_duration(seller[:average_visit_duration_seconds])
        ]
      end
    end
  end
end
