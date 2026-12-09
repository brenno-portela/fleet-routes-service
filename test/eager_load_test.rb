# frozen_string_literal: true

require 'test_helper'

# O CI roda com eager_load = false; em staging/produção ele é true. Aqui os erros de nome de arquivo e
# constante (Zeitwerk) aparecem antes do deploy.
class Rotas::EagerLoadTest < Minitest::Test
  def test_eager_loads_all_application_files
    Rails.application.eager_load!
  end
end
