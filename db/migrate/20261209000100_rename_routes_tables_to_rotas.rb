# frozen_string_literal: true

# PR 9: o domínio passa a viver no módulo Rotas, com o prefixo `rotas_` em todas as tabelas (o mesmo
# nome que terá no MinumBi). Só renomeia: dados, colunas e índices são os mesmos, e o `rename_table`
# do Rails renomeia também a sequência da chave primária e os índices com nome padrão.
class RenameRoutesTablesToRotas < ActiveRecord::Migration[7.1]
  TABLES = {
    routes: :rotas_routes,
    route_stops: :rotas_route_stops,
    stop_attendances: :rotas_stop_attendances,
    visit_events: :rotas_visit_events
  }.freeze

  def change
    TABLES.each { |from, to| rename_table from, to }
  end
end
