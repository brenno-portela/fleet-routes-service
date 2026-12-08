# frozen_string_literal: true

module Api
  module V1
    # Controller para endpoints de relatórios e exportação Excel
    class RouteReportsController < BaseController
      FILTER_LABELS = {
        state: 'Estado',
        seller_uid: 'Vendedor',
        status: 'Status',
        route_type: 'Tipo',
        date_from: 'De',
        date_to: 'Até',
        search: 'Busca'
      }.freeze

      def show
        filters = build_filter_params
        report = Routes::ReportBuilder.call(filters: filters)

        response_json = {
          summary: report[:summary],
          sellers: report[:sellers],
          routes_count: report[:meta][:total_matching_routes],
          meta: report[:meta]
        }

        render json: response_json, status: :ok
      end

      def export
        filters = build_filter_params
        filter_labels = build_filter_labels(filters)

        # O workbook do caxlsx fica inteiro em memória: a exportação sempre usa o limite máximo
        report = Routes::ReportBuilder.call(filters: filters.merge(limit: Routes::ReportBuilder::MAX_REPORT_LIMIT))
        excel_binary = Routes::ExcelExporter.call(report: report, filter_labels: filter_labels)

        send_data excel_binary,
                  filename: "relatorio_rotas_#{Date.current.strftime('%Y%m%d')}.xlsx",
                  type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                  disposition: 'attachment'
      end

      private

      def build_filter_params
        params.permit(:date_from, :date_to, :status, :seller_uid, :state, :route_type, :search, :limit, status: [])
              .to_h.symbolize_keys
      end

      def build_filter_labels(filters)
        FILTER_LABELS.filter_map do |key, label|
          value = filters[key]
          next if value.blank? || (key == :route_type && value == 'all')

          "#{label}: #{Array(value).join(', ')}"
        end
      end
    end
  end
end
