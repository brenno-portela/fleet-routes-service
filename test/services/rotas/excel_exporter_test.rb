# frozen_string_literal: true

require 'test_helper'
require 'zip'

class Rotas::ExcelExporterTest < ActiveSupport::TestCase
  def setup
    @base_date = Date.today

    @route = Rotas::Route.create!(
      name: 'Rota para Excel',
      seller_uid: 'seller_001',
      seller_name: 'João Silva',
      seller_email: 'joao@teste.com',
      status: Rotas::Route::STATUS_COMPLETED,
      due_date: @base_date,
      target_completion_percent: 90,
      state: 'SP',
      estimated_distance_meters: 50_000,
      assignment_notes: 'Notas importantes'
    )

    @stop = @route.route_stops.create!(
      customer_id: 'cust_001',
      customer_name: 'Cliente A',
      latitude: -23.55052,
      longitude: -46.633308,
      order: 1,
      status: Rotas::RouteStop::STATUS_VISITED
    )

    @attendance = @stop.stop_attendances.create!(
      check_in_at: Time.now - 2.hours,
      check_out_at: Time.now - 1.hour,
      status: Rotas::StopAttendance::STATUS_VISITED
    )

    @report = Rotas::ReportBuilder.call
  end

  def test_generates_valid_xlsx_binary_stream
    excel_binary = Rotas::ExcelExporter.call(report: @report)

    assert_instance_of String, excel_binary
    assert excel_binary.bytesize.positive?
    assert_equal 'PK', excel_binary[0..1]
  end

  def test_contains_four_required_sheets
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    assert_equal ['Resumo Executivo', 'Rotas', 'Paradas e Clientes', 'Desempenho Vendedores'], sheets.keys
  end

  def test_populates_data_and_styles_without_exceptions
    assert_nothing_raised do
      Rotas::ExcelExporter.call(
        report: @report,
        filter_labels: ['SP', 'Data: 01/01/2024', 'Vendedor: João']
      )
    end
  end

  def test_exports_with_filter_labels
    sheets = read_sheets(
      Rotas::ExcelExporter.call(report: @report, filter_labels: ['Estado: SP', 'Status: Concluído'])
    )

    assert_includes sheets['Resumo Executivo'], 'Filtros Aplicados: Estado: SP, Status: Concluído'
  end

  def test_exports_empty_report
    empty_report = Rotas::ReportBuilder.call(filters: { seller_uid: 'non_existent' })

    excel_binary = Rotas::ExcelExporter.call(report: empty_report)

    assert excel_binary.bytesize.positive?
    assert_equal 'PK', excel_binary[0..1]
  end

  def test_summary_sheet_includes_kpis
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    assert_includes sheets['Resumo Executivo'], 'Total de Rotas'
    assert_includes sheets['Resumo Executivo'], 'Rotas Concluídas'
  end

  def test_routes_sheet_includes_headers
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    assert_includes sheets['Rotas'], 'Nome da Rota'
    assert_includes sheets['Rotas'], 'Vendedor'
  end

  def test_stops_sheet_includes_data
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    assert_includes sheets['Paradas e Clientes'], 'Cliente A'
  end

  def test_stops_sheet_shows_times_in_sao_paulo_time_zone
    @attendance.update!(check_in_at: Time.utc(2026, 11, 19, 15, 0), check_out_at: Time.utc(2026, 11, 19, 16, 0))

    sheets = read_sheets(Rotas::ExcelExporter.call(report: Rotas::ReportBuilder.call))

    # 15:00 UTC = 12:00 em America/Sao_Paulo (UTC-3, sem horário de verão)
    assert_includes sheets['Paradas e Clientes'], '19/11/2026 12:00'
    assert_includes sheets['Paradas e Clientes'], '19/11/2026 13:00'
  end

  def test_sellers_sheet_includes_metrics
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    assert_includes sheets['Desempenho Vendedores'], 'João Silva'
  end

  def test_call_class_method_delegates_to_instance
    excel_binary = Rotas::ExcelExporter.call(report: @report)

    assert_instance_of String, excel_binary
    assert_equal 'PK', excel_binary[0..1]
  end

  def test_summary_sheet_shows_truncation_notice
    Rotas::Route.create!(name: 'Outra rota', seller_uid: 'seller_002', status: Rotas::Route::STATUS_PLANNED)
    report = Rotas::ReportBuilder.call(filters: { limit: 1 })

    sheets = read_sheets(Rotas::ExcelExporter.call(report: report))

    assert_includes sheets['Resumo Executivo'], 'Exibindo 1 de 2 rotas'
  end

  def test_summary_sheet_has_no_truncation_notice_when_everything_fits
    sheets = read_sheets(Rotas::ExcelExporter.call(report: @report))

    refute_includes sheets['Resumo Executivo'], 'Exibindo'
  end

  def test_exports_a_report_without_meta
    report = @report.except(:meta)

    sheets = read_sheets(Rotas::ExcelExporter.call(report: report))

    refute_includes sheets['Resumo Executivo'], 'Exibindo'
  end

  private

  # Retorna { nome_da_aba => xml_da_aba }. O caxlsx grava strings inline, então o texto fica no XML da aba.
  def read_sheets(binary)
    entries = {}
    Zip::File.open_buffer(StringIO.new(binary)) do |zip|
      zip.each { |entry| entries[entry.name] = entry.get_input_stream.read.force_encoding('UTF-8') }
    end

    names = entries.fetch('xl/workbook.xml').scan(/<sheet [^>]*name="([^"]+)"/).flatten
    names.each_with_index.to_h { |name, idx| [name, entries.fetch("xl/worksheets/sheet#{idx + 1}.xml")] }
  end
end
