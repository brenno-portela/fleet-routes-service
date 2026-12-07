# frozen_string_literal: true

module Routes
  module Spreadsheet
    # Formatadores compartilhados pelas abas. Mantêm o mesmo texto e arredondamento do relatório original.
    module Formatting
      DATE_FORMAT = '%d/%m/%Y'
      DATE_TIME_FORMAT = '%d/%m/%Y %H:%M'

      private

      def format_date(date)
        date&.strftime(DATE_FORMAT)
      end

      def format_time(time)
        time&.strftime(DATE_TIME_FORMAT)
      end

      def format_percent(value)
        return '0.00%' if value.zero?

        "#{value.round(2)}%"
      end

      def percentage(part, whole)
        return 0 if whole.zero?

        ((part.to_f / whole) * 100).round(2)
      end

      def format_distance(meters)
        return '0.00' if meters.nil? || meters.zero?

        (meters.to_f / 1000).round(2)
      end

      def format_duration(seconds)
        return '-' if seconds.nil? || seconds.zero?

        hours = seconds / 3600
        minutes = (seconds % 3600) / 60
        secs = seconds % 60

        "#{hours}h#{minutes}m#{secs}s"
      end
    end
  end
end
