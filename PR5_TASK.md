# TASK: PR 5 — REST API Controllers, Serializers & Integration Tests

## ROLE & CONTEXT
You are a senior Ruby on Rails engineer working in `fleet-routes-service`.
PR 1 (math/geospatial), PR 2 (ActiveRecord models), PR 3 (transactional services), and PR 4 (reports & Excel streaming) are complete.

## OBJECTIVE
Implement PR 5: expose the complete module via standard RESTful API endpoints.
Includes Rails routing, API controllers with strong parameters, unified error handling, JSON serializers, synchronous Excel streaming endpoint, and integration tests using Minitest.

---

## FILES TO CREATE

1. `config/routes.rb`
2. `app/controllers/api/v1/base_controller.rb`
3. `app/controllers/api/v1/routes_controller.rb`
4. `app/controllers/api/v1/route_reports_controller.rb`
5. `app/serializers/route_serializer.rb`
6. `test/controllers/api/v1/routes_controller_test.rb`
7. `test/controllers/api/v1/route_reports_controller_test.rb`

---

## SPECIFICATIONS

### 1. Routes Definition (`config/routes.rb`)
```ruby
# frozen_string_literal: true

Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      resources :routes, only: %i[index show update destroy] do
        collection do
          get :report, to: 'route_reports#show'
          get :export, to: 'route_reports#export'
        end
      end
    end
  end
end
```

### 2. Base API Controller (`app/controllers/api/v1/base_controller.rb`)
- Inherits from `ActionController::API`.
- Unified rescue handlers:
  - `Routes::RouteNotFoundError` -> render JSON `{ error: exception.message }`, status `:not_found` (404).
  - `Routes::InvalidAssignmentError` -> render JSON `{ error: exception.message }`, status `:unprocessable_entity` (422).
  - `Routes::AuditedRouteModificationError` -> render JSON `{ error: exception.message }`, status `:forbidden` (403) or `:unprocessable_entity` (422).
  - `ActionController::ParameterMissing` -> render JSON `{ error: exception.message }`, status `:bad_request` (400).
- Context helper: extracts `current_user_uid` and `current_user_name` from request headers (e.g. `X-User-UID`, `X-User-Name` or standard auth payload).

### 3. Routes Controller (`app/controllers/api/v1/routes_controller.rb`)
- **`GET /api/v1/routes`**:
  - Filter parameters: `status`, `seller_uid`, `state`, `date_from`, `date_to`, `search`, `limit` (default 50).
  - Returns JSON array of routes serialized with summary stops count, completion percentage, and status.
- **`GET /api/v1/routes/:id`**:
  - Loads route with `route_stops`, `stop_attendances`, and `visit_events`.
  - Computes telemetry via `Routes::TelemetryCalculator`.
  - Returns complete JSON representation (route metadata, ordered stops, attendances list, and telemetry).
- **`PUT/PATCH /api/v1/routes/:id`**:
  - Strong parameters: permit `name`, `seller_uid`, `seller_name`, `seller_email`, `due_date`, `target_completion_percent`, `notes`, `customers: [...]`, `estimate: [...]`.
  - Invokes `Routes::UpdateAssignment.call(...)`.
  - Returns updated route JSON, status `:ok` (200).
- **`DELETE /api/v1/routes/:id`**:
  - Invokes `Routes::DeleteRoute.call(params[:id])`.
  - Returns `{ success: true, message: 'Rota excluída com sucesso.' }`, status `:ok` (200) or `:no_content` (204).

### 4. Route Reports Controller (`app/controllers/api/v1/route_reports_controller.rb`)
- **`GET /api/v1/routes/report`**:
  - Passes query parameters to `Routes::ReportBuilder.call(filters: params)`.
  - Returns JSON containing `{ summary:, sellers:, routes_count: }`.
- **`GET /api/v1/routes/export`**:
  - Calls `Routes::ReportBuilder.call(filters: params)`.
  - Calls `Routes::ExcelExporter.call(report: report, filter_labels: build_filter_labels(params))`.
  - Streams binary `.xlsx` directly via `send_data`:
    ```ruby
    send_data excel_binary,
              filename: "relatorio_rotas_#{Date.today.strftime('%Y%m%d')}.xlsx",
              type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              disposition: 'attachment'
    ```

### 5. Serializer (`app/serializers/route_serializer.rb`)
- Standard PORO (Plain Old Ruby Object) serializer:
  - `RouteSerializer.render(route, detailed: false)`
  - Formats numbers, dates in ISO 8601 or readable format, and nests stops, attendances, and telemetry cleanly.

---

## INTEGRATION TEST SUITE SPECIFICATION (Minitest)

### `test/controllers/api/v1/routes_controller_test.rb`
1. `test_index_lists_routes_with_filters`
2. `test_show_returns_route_with_stops_and_telemetry`
3. `test_show_returns_404_for_non_existent_route`
4. `test_update_modifies_route_successfully`
5. `test_update_returns_403_or_422_when_audit_lock_triggered`
6. `test_destroy_removes_route_and_associated_stops`

### `test/controllers/api/v1/route_reports_controller_test.rb`
1. `test_report_returns_summary_kpi_json`
2. `test_export_streams_excel_spreadsheet_attachment`

---

## VERIFICATION COMMANDS
```bash
bundle exec rake test
bundle exec rubocop app/controllers/ app/serializers/ config/routes.rb
```

## COMMIT & PUSH
```bash
git add .
git commit -m "feat(routes): implement PR5 - REST API controllers, serializers and integration tests"
git push origin main
```

