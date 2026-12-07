# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Base das abas. Cada subclasse define SHEET_NAME e implementa #build(sheet).
    class BaseSheet
      include Formatting

      attr_reader :report, :styles, :filter_labels

      def initialize(report:, styles:, filter_labels: [])
        @report = report
        @styles = styles
        @filter_labels = filter_labels
      end

      def add_to(workbook)
        workbook.add_worksheet(name: self.class::SHEET_NAME) { |sheet| build(sheet) }
      end

      private

      def header_row(sheet, headers)
        sheet.add_row headers, style: styles[:header]
      end
    end
  end
end
