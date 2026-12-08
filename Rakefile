# frozen_string_literal: true

# O ambiente precisa estar carregado para as tarefas db:* (ex.: rake db:migrate no Cloud Run Job).
# Não há db/schema.rb: use sempre db:migrate (não db:schema:load).
require_relative 'config/environment'
require 'rake/testtask'

Rails.application.load_tasks

Rake::TestTask.new(:test) do |t|
  t.libs << 'test'
  t.libs << 'app'
  t.pattern = 'test/**/*_test.rb'
  t.verbose = true
  t.warning = false
end

task default: :test
