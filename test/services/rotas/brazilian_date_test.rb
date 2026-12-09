# frozen_string_literal: true

require 'test_helper'

# PR 9: as telas usam <input type="date">, que envia AAAA-MM-DD. DD/MM/AAAA segue aceito e qualquer outro
# formato segue recusado.
class Rotas::BrazilianDateTest < Minitest::Test
  def test_accepts_date_objects_as_they_are
    date = Date.new(2026, 12, 15)

    assert_same date, Rotas::BrazilianDate.parse(date)
  end

  def test_accepts_dd_mm_yyyy
    assert_equal Date.new(2026, 12, 15), Rotas::BrazilianDate.parse('15/12/2026')
    assert_equal Date.new(2026, 12, 15), Rotas::BrazilianDate.parse(' 15/12/2026 ')
  end

  def test_accepts_yyyy_mm_dd_from_a_date_input
    assert_equal Date.new(2026, 12, 15), Rotas::BrazilianDate.parse('2026-12-15')
  end

  def test_rejects_any_other_format_and_nonexistent_dates
    ['2026/12/15', '15-12-2026', '5/3/2027', '2026-1-5', '20261215', 'abc', '', nil,
     '31/02/2026', '2026-02-31', '2026-12-15T10:00:00'].each do |value|
      assert_nil Rotas::BrazilianDate.parse(value), "esperava nil para #{value.inspect}"
    end
  end

  def test_invalid_format_keeps_the_same_error_message
    error = assert_raises(Rotas::InvalidFilterError) { Rotas::Route.parse_filter_date('2026/12/15') }

    assert_equal 'Data inválida: 2026/12/15. Use o formato DD/MM/AAAA.', error.message
  end

  def test_output_stays_dd_mm_yyyy
    assert_equal '15/12/2026', Rotas::BrazilianDate.format_date(Rotas::BrazilianDate.parse('2026-12-15'))
  end
end
