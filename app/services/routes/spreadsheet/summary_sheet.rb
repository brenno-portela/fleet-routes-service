# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Aba "Resumo Executivo": título, filtros aplicados e indicadores-chave.
    class SummarySheet < BaseSheet
      SHEET_NAME = 'Resumo Executivo'
      COLUMN_WIDTHS = [40, 20].freeze

      private

      def build(sheet)
        add_title(sheet)
        sheet.add_row []
        add_kpis(sheet)
        sheet.column_widths(*COLUMN_WIDTHS)
      end

      def add_title(sheet)
        sheet.add_row ['RELATÓRIO DE ROTAS', nil, nil, nil, nil, nil], style: styles[:header]
        sheet.merge_cells 'A1:F1'
        sheet.add_row ["Data de Geração: #{format_time(Time.current)}"]
        sheet.add_row ["Filtros Aplicados: #{filter_labels.join(', ')}"] if filter_labels.any?
      end

      def add_kpis(sheet)
        sheet.add_row ['INDICADORES-CHAVE (KPIs)', nil], style: styles[:subheader]
        sheet.merge_cells "A#{sheet.rows.count}:B#{sheet.rows.count}"

        kpi_rows.each do |label, value|
          sheet.add_row [label, value], style: [styles[:kpi_label], styles[:kpi_value]]
        end
        add_truncation_notice(sheet)
      end

      # KPIs cobrem todas as rotas filtradas; as abas de detalhe mostram só as primeiras (limite do relatório)
      def add_truncation_notice(sheet)
        meta = report[:meta]
        return unless meta && meta[:truncated]

        sheet.add_row []
        sheet.add_row ["Exibindo #{meta[:returned_routes]} de #{meta[:total_matching_routes]} rotas"]
      end

      def kpi_rows
        summary = report[:summary]

        [
          ['Total de Rotas', summary[:total_routes]],
          ['Rotas Concluídas', summary[:completed_routes]],
          ['Taxa de Conclusão (%)', format_percent(summary[:completion_rate_percent])],
          ['Total de Paradas', summary[:total_stops]],
          ['Cobertura de Feedbacks (%)', format_percent(summary[:feedback_coverage_percent])],
          ['Distância Total Percorrida (km)', format_distance(summary[:total_actual_distance_meters])],
          ['Distância Total Planejada (km)', format_distance(summary[:total_planned_distance_meters])]
        ]
      end
    end
  end
end
