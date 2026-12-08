# frozen_string_literal: true

module Routes
  module Report
    # Contas compartilhadas pelos KPIs do relatório
    module Calculations
      module_function

      def safe_division(numerator, denominator)
        return 0.0 if denominator.zero? || numerator.zero?

        (numerator / denominator).round(2)
      end

      # AVG do SQL ignora nulos; sem atendimentos, a média é zero
      def rounded_average(value)
        value ? value.to_f.round : 0
      end
    end
  end
end
