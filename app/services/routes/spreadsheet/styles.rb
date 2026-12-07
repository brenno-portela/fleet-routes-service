# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Paleta da marca e estilos reutilizáveis entre as abas.
    module Styles
      COLOR_PRIMARY = 'FF00463A'        # Brand Primary (dark teal)
      COLOR_ACCENT = 'FF00D2AE'         # Energy Teal
      COLOR_LIGHT = 'FFA4E0CE'          # Light
      COLOR_WHITE = 'FFFFFFFF'          # White
      COLOR_GRAY = 'FFF5F5F5'           # Light gray background
      COLOR_BORDER = 'FFBFBFBF'

      def self.register(workbook)
        border = { style: :thin, color: COLOR_BORDER }
        styles = workbook.styles

        {
          header: styles.add_style(
            bg_color: COLOR_PRIMARY, fg_color: COLOR_WHITE, b: true, border: border,
            alignment: { horizontal: :center, vertical: :center }
          ),
          subheader: styles.add_style(
            bg_color: COLOR_ACCENT, fg_color: COLOR_WHITE, b: true, border: border,
            alignment: { horizontal: :left, vertical: :center }
          ),
          kpi_label: styles.add_style(
            bg_color: COLOR_LIGHT, fg_color: COLOR_PRIMARY, b: true, border: border,
            alignment: { horizontal: :left, vertical: :center }
          ),
          kpi_value: styles.add_style(
            bg_color: COLOR_GRAY, border: border,
            alignment: { horizontal: :center, vertical: :center }
          )
        }
      end
    end
  end
end
