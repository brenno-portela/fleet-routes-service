# frozen_string_literal: true

source 'https://rubygems.org'

ruby '>= 3.2.0'

gem 'actionpack', '~> 7.1'
gem 'activerecord', '~> 7.1'
gem 'caxlsx', '~> 4.0'
gem 'railties', '~> 7.1'
gem 'tzinfo-data'

group :development, :test do
  gem 'debug', platforms: %i[mri windows]
  gem 'rubocop', '~> 1.68', require: false
  gem 'rubocop-performance', require: false
  gem 'sqlite3', '~> 1.7', platforms: %i[mri windows]
end

group :test do
  gem 'simplecov', require: false
end
