# frozen_string_literal: true

require 'caxlsx'

module Routes
  # Gera o relatório de rotas em .xlsx com 4 abas. Cada aba é uma classe em Routes::Spreadsheet.
  class ExcelExporter
    def self.call(report:, filter_labels: [])
      new.call(report: report, filter_labels: filter_labels)
    end

    def call(report:, filter_labels: [])
      package = Axlsx::Package.new
      workbook = package.workbook
      styles = Spreadsheet::Styles.register(workbook)

      sheets.each do |sheet_class|
        sheet_class.new(report: report, styles: styles, filter_labels: filter_labels).add_to(workbook)
      end

      package.to_stream.read
    end

    private

    def sheets
      [
        Spreadsheet::SummarySheet,
        Spreadsheet::RoutesSheet,
        Spreadsheet::StopsSheet,
        Spreadsheet::SellersSheet
      ]
    end
  end
end
