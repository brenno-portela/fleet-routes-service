# frozen_string_literal: true

module Routes
  # Formato de data da API: apenas DD/MM/AAAA (operação exclusivamente no Brasil)
  module BrazilianDate
    FORMAT = '%d/%m/%Y'
    PATTERN = %r{\A\d{2}/\d{2}/\d{4}\z}

    module_function

    # Date para DD/MM/AAAA válido; nil para qualquer outro formato ou data inexistente (ex.: 31/02/2026)
    def parse(value)
      return value if value.is_a?(Date)
      return value.to_date if value.is_a?(Time)

      text = value.to_s.strip
      return nil unless PATTERN.match?(text)

      Date.strptime(text, FORMAT)
    rescue Date::Error
      nil
    end

    def format_date(date)
      date&.strftime(FORMAT)
    end
  end
end
