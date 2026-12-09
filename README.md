# Fleet Routes Service (Ruby / Rails)

[![CI](https://github.com/brenno-portela/fleet-routes-service/actions/workflows/ci.yml/badge.svg)](https://github.com/brenno-portela/fleet-routes-service/actions/workflows/ci.yml)

Módulo backend em **Ruby on Rails** (modo API) para gestão, auditoria, telemetria e acompanhamento de rotas de frotas e equipes de campo, migrado a partir do módulo original de histórico de rotas.

Repositório oficial: [https://github.com/brenno-portela/fleet-routes-service.git](https://github.com/brenno-portela/fleet-routes-service.git)

---

## ⚙️ Requisitos

* Ruby **>= 3.2**
* Bundler
* SQLite3 (os testes usam banco em memória)

```bash
bundle install
```

A aplicação usa `pt-BR` como locale padrão (`config/locales/pt-BR.yml`) e fuso horário `America/Sao_Paulo`.

---

## 🚀 Status da Migração

### ✅ PR 1 — Fundação & Cálculos Matemáticos de Geolocalização
* **`Rotas::HaversineDistance`** (`app/services/rotas/haversine_distance.rb`):
  * Fórmula de Haversine esférica com raio calibrado em 6.371.008,8 m.
  * Cálculo de distância geodésica em metros e validação de coordenadas.
  * Auditoria de presença do vendedor (`assess_proximity`):
    * **No local / Próximo:** ≤ 150 m (`:success`)
    * **Nas proximidades:** ≤ 500 m (`:info`)
    * **Distante:** ≤ 1.500 m (`:warning`)
    * **Muito distante:** > 1.500 m (`:error`)
  * Formatação de distâncias em metros e quilômetros no padrão pt-BR.
* **`Rotas::TelemetryCalculator`** (`app/services/rotas/telemetry_calculator.rb`):
  * Discrepância e variância percentual entre realizado e planejado.
  * Formatação de durações e cálculo de permanência em visitas.

### ✅ PR 2 — Modelagem Relacional & Migrations ActiveRecord
* **Migrations** (`db/migrate/`):
  * `rotas_routes`: índices compostos para listagem e auditoria.
  * `rotas_route_stops`: integridade referencial (`on_delete: :cascade`) e unicidade de ordem por rota.
  * `rotas_stop_attendances`: relação 1:N de visitas e revisitas por parada.
  * `rotas_visit_events`: amostras de GPS e telemetria.
* **Modelos** (`app/models/`):
  * **`Rotas::Route`**: associações, meta e taxa de conclusão (`completion_percent`), trava de auditoria (`recorded_execution?`) e scopes de filtro.
  * **`Rotas::RouteStop`**: validação de coordenadas e limite de 24 paradas por rota (`MAX_STOPS_PER_ROUTE`).
  * **`Rotas::StopAttendance`**: check-out após check-in e cálculo automático da duração do atendimento.
  * **`Rotas::VisitEvent`**: tipo de evento, coordenadas e scopes cronológicos.

### ✅ PR 3 — Serviços Transacionais & Trava de Auditoria
* **`Rotas::UpdateAssignment`**: atualiza vendedor, vencimento, meta e paradas da rota dentro de transação com lock pessimista. Rotas com execução registrada (check-in, feedback ou navegação) só aceitam edição de detalhes administrativos.
* **`Rotas::DeleteRoute`**: exclusão transacional com lock, cascateando paradas, atendimentos e eventos. **Rotas com execução registrada (status em andamento/concluída, paradas com atendimento ou qualquer evento GPS) não podem ser excluídas**: a API responde `422`. Rotas criadas por engano e já executadas exigem um fluxo próprio (exclusão lógica ou papel admin), ainda não implementado.
* **`Rotas::BrazilianDate`**: parsing de datas nos formatos `DD/MM/AAAA` e `AAAA-MM-DD` (o do `<input type="date">`); qualquer outro formato é recusado.
* **Erros de domínio** (um arquivo por classe, herdando de `Rotas::Error`): `RouteNotFoundError`, `InvalidAssignmentError`, `AuditedRouteModificationError`, `InvalidFilterError`.

### ✅ PR 4 — Relatórios & Exportação Excel
* **`Rotas::ReportBuilder`**: aplica filtros (período, status, vendedor, UF, tipo, busca) e calcula KPIs gerais e por vendedor.
* **`Rotas::ExcelExporter`**: gera planilha `.xlsx` com `caxlsx` em 4 abas estilizadas — Resumo Executivo, Rotas, Paradas e Clientes, Desempenho Vendedores.

### ✅ PR 5 — API REST, Serializers & Testes de Integração
* **`Api::V1::BaseController`**: tratamento unificado de erros com respostas JSON em pt-BR. Identifica o usuário pelos headers `X-User-UID` e `X-User-Name`.
* **`Rotas::RouteSerializer`**: serialização resumida (listagem) e detalhada (paradas e telemetria).

#### Endpoints

| Método | Rota | Descrição |
|---|---|---|
| `GET` | `/api/v1/routes` | Lista rotas (filtros: `status`, `seller_uid`, `state`, `date_from`, `date_to`, `search`, `limit` até 200) |
| `GET` | `/api/v1/routes/:id` | Detalha uma rota com paradas e telemetria |
| `PATCH/PUT` | `/api/v1/routes/:id` | Atualiza atribuição da rota (payload em `route`) |
| `POST` | `/api/v1/routes` | Cria rota com paradas (payload em `route`; `route_type`: `shared` ou `seller_planned`; `external_id` opcional) |
| `DELETE` | `/api/v1/routes/:id` | Exclui a rota e seus dados associados (recusa rotas com execução registrada) |
| `POST` | `/api/v1/routes/:route_id/stops/:stop_id/attendances` | Check-in/check-out da parada (`attendance_action`: `check_in` ou `check_out`) |
| `POST` | `/api/v1/routes/:route_id/visit_events` | Ingestão de eventos GPS/visita: `{ event: {...} }` ou `{ events: [...] }` (lote atômico) |
| `GET` | `/api/v1/routes/report` | KPIs, métricas por vendedor e `meta` (JSON). Aceita `limit` (padrão 500, máx. 2.000) |
| `GET` | `/api/v1/routes/export` | Download do relatório em `.xlsx` (sempre com o limite máximo de rotas nas abas de detalhe) |

#### Atendimentos e eventos (PR 6)

* **`Rotas::CreateRoute`**, **`Rotas::RecordAttendance`** e **`Rotas::IngestVisitEvents`**: serviços transacionais. O parâmetro do atendimento é `attendance_action` (e não `action`, reservado pelo Rails).
* Rota concluída quando todas as paradas estão resolvidas (`visited`/`not_visited`) e ao menos uma foi visitada; sem nenhuma visita fica `not_completed`. `awaiting_feedback` não conta como resolvida.
* A distância real (`routes.actual_distance_meters`) é recalculada a cada ingestão sobre todos os eventos, por `recorded_at`. Todo evento exige coordenadas válidas.
* Qualquer atendimento ou evento GPS ativa a trava de auditoria (`Route#recorded_execution?`).

#### Telemetria e consultas (PR 7)

* **`Rotas::TelemetryCalculator.for_route`**: telemetria da rota (distância planejada x real, variância, tempo parado x em trânsito, amostras GPS, cobertura de feedback). Trabalha só em memória sobre associações carregadas.
  * Tempo total da rota: diferença entre o primeiro e o último evento GPS (2 ou mais); senão, entre o menor `check_in_at` e o maior `check_out_at`; senão, zero.
* **Serializer**: o resumo traz `actual_distance_meters` e `recorded_execution`; o detalhe traz `telemetry` e, em cada parada, `attendances` com proximidade (`proximity_status` e `proximity_label`). `GET /routes` e `GET /routes/:id` usam preload e não fazem consultas por rota/parada.
* **Relatório**: a lista de rotas é limitada por `limit`; os KPIs (`summary` e `sellers`) usam agregação SQL sobre o conjunto filtrado completo, e `meta` informa `total_matching_routes`, `returned_routes`, `truncated` e `limit`. `limit` inválido responde `400`. Na planilha, a aba Resumo mostra `Exibindo N de M rotas` quando há truncamento.
* **Cobertura**: o SimpleCov gera o relatório em `coverage/` (artefato `coverage` no CI). Ainda não há gate de cobertura mínima.

#### Staging no GCP (PR 8)

* **Autenticação de serviço**: toda a API `/api/v1` exige `Authorization: Bearer <SERVICE_API_TOKEN>`. Fora do ambiente de teste, **sem `SERVICE_API_TOKEN` configurado a API responde `401` para tudo** (falha fechada). A comparação usa SHA-256 + `secure_compare`.
* **Identidade do usuário**: os headers `X-User-UID` e `X-User-Name` (padrão `anonymous`/`Unknown`) são repassados pelo gateway e **só são confiáveis atrás dele**, com o Cloud Run privado (IAM). O Rails não valida login nem JWT de usuário.
* **`GET /up`**: healthcheck sem autenticação (`200` com o banco disponível, `503` sem). Use como *startup probe* do Cloud Run, não como liveness.
* **Banco**: SQLite em desenvolvimento e teste; PostgreSQL (`DATABASE_URL`) em `staging` e `production`. A gem `pg` só é instalada nesses grupos (o CI usa `BUNDLE_WITHOUT=staging:production`). Migrations: `bundle exec rake db:migrate` (não há `db/schema.rb`).
* **CORS**: `CORS_ALLOWED_ORIGINS` (lista separada por vírgula; padrão vazio: nenhuma origem liberada). Só tem efeito para chamadas feitas direto pelo navegador.
* **Contêiner**: `Dockerfile` multi-stage (`ruby:3.3-slim`, usuário não root, Puma na porta `$PORT`). O CI constrói a imagem, roda as migrations contra um PostgreSQL e confere `/up` e a autenticação.
* Runbook completo em [docs/DEPLOYMENT_GCP.md](docs/DEPLOYMENT_GCP.md).

#### Códigos de erro| Status | Situação |
|---|---|
| `400` | Parâmetro obrigatório ausente ou filtro inválido |
| `401` | Token de serviço ausente ou inválido |
| `404` | Rota ou parada não encontrada |
| `422` | Dados de atribuição inválidos, erro de atendimento, validação de modelo ou trava de auditoria |

---

## 🧪 Como Rodar os Testes (Minitest)

Toda a suíte usa **Minitest** com SQLite3 em memória; o schema é recriado a cada execução.

```bash
# Suíte completa:
bundle exec rake test

# Por arquivo:
bundle exec ruby -Ilib:app:test test/models/route_test.rb
```

| Camada | Arquivos |
|---|---|
| Modelos | `route_test.rb`, `route_stop_test.rb`, `stop_attendance_test.rb`, `visit_event_test.rb` |
| Serviços | `haversine_distance_test.rb`, `telemetry_calculator_test.rb`, `update_assignment_test.rb`, `delete_route_test.rb`, `create_route_test.rb`, `record_attendance_test.rb`, `ingest_visit_events_test.rb`, `telemetry_calculator_detailed_test.rb`, `report_builder_test.rb`, `excel_exporter_test.rb` |
| Serializers | `route_serializer_test.rb` |
| Infra | `eager_load_test.rb` |
| Controllers | `health_controller_test.rb`, `authentication_test.rb`, `routes_controller_test.rb`, `route_reports_controller_test.rb`, `stop_attendances_controller_test.rb`, `visit_events_controller_test.rb` |

### Integração Contínua

A suíte roda automaticamente no **GitHub Actions** a cada push e Pull Request (`.github/workflows/ci.yml`), junto com o RuboCop. Os resultados ficam na aba **Actions** do repositório. Veja o guia completo em [docs/CI.md](docs/CI.md).

---

## 📁 Estrutura do Repositório

```text
fleet-routes-service/
├── Gemfile
├── Rakefile
├── config.ru
├── app/
│   ├── controllers/api/v1/
│   │   ├── base_controller.rb           # Tratamento de erros e usuário atual
│   │   ├── routes_controller.rb         # CRUD de rotas
│   │   └── route_reports_controller.rb  # Relatório JSON e exportação Excel
│   ├── models/
│   │   ├── application_record.rb
│   │   ├── route.rb
│   │   ├── route_stop.rb
│   │   ├── stop_attendance.rb
│   │   └── visit_event.rb
│   ├── serializers/
│   │   └── route_serializer.rb
│   └── services/routes/
│       ├── haversine_distance.rb
│       ├── telemetry_calculator.rb
│       ├── update_assignment.rb
│       ├── delete_route.rb
│       ├── report_builder.rb
│       ├── excel_exporter.rb
│       ├── brazilian_date.rb
│       ├── error.rb
│       ├── route_not_found_error.rb
│       ├── invalid_assignment_error.rb
│       ├── invalid_filter_error.rb
│       └── audited_route_modification_error.rb
├── config/
│   ├── application.rb
│   ├── boot.rb
│   ├── environment.rb
│   ├── database.yml
│   ├── routes.rb
│   └── locales/pt-BR.yml
├── db/migrate/
│   ├── 20261110000001_create_routes.rb
│   ├── 20261110000002_create_route_stops.rb
│   ├── 20261110000003_create_stop_attendances.rb
│   ├── 20261110000004_create_visit_events.rb
│   └── 20261209000100_rename_routes_tables_to_rotas.rb   # PR 9: tabelas passam a rotas_*
└── test/
    ├── test_helper.rb                   # Bootstrap do Minitest com SQLite3 em memória
    ├── controllers/api/v1/
    ├── models/rotas/
    ├── serializers/rotas/
    └── services/rotas/
```
