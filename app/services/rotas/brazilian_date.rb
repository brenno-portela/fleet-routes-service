# frozen_string_literal: true

module Rotas
  # Datas de entrada: DD/MM/AAAA (o formato da operação, exclusivamente no Brasil) e AAAA-MM-DD, que é o
  # que o <input type="date"> das telas envia. A saída (format_date) continua DD/MM/AAAA.
  module BrazilianDate
    FORMAT = '%d/%m/%Y'
    PATTERN = %r{\A\d{2}/\d{2}/\d{4}\z}
    ISO_FORMAT = '%Y-%m-%d'
    ISO_PATTERN = /\A\d{4}-\d{2}-\d{2}\z/

    module_function

    # Date para Date, DD/MM/AAAA ou AAAA-MM-DD válidos; nil para qualquer outro formato ou data
    # inexistente (ex.: 31/02/2026 ou 2026-02-31)
    def parse(value)
      return value if value.is_a?(Date)
      return value.to_date if value.is_a?(Time)

      text = value.to_s.strip
      return Date.strptime(text, FORMAT) if PATTERN.match?(text)
      return Date.strptime(text, ISO_FORMAT) if ISO_PATTERN.match?(text)

      nil
    rescue Date::Error
      nil
    end

    def format_date(date)
      date&.strftime(FORMAT)
    end
  end
end
