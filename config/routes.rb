# frozen_string_literal: true

Rails.application.routes.draw do
  # Healthcheck (startup probe do Cloud Run); fora do namespace da API, sem autenticação
  get 'up', to: 'health#show'

  namespace :api do
    namespace :v1 do
      resources :routes, only: %i[index show create update destroy] do
        collection do
          get :report, to: 'route_reports#show'
          get :export, to: 'route_reports#export'
        end
        resources :visit_events, only: %i[create]
        resources :stops, only: [] do
          resources :attendances, only: %i[create], controller: 'stop_attendances'
        end
      end
    end
  end
end
