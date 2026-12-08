# frozen_string_literal: true

# CORS só vale para chamadas feitas pelo navegador. Com o Cloud Run privado e só o gateway chamando a API
# (servidor para servidor), ele não tem efeito; passa a importar se um frontend chamar a API direto.
# O padrão é vazio: nenhuma origem liberada e o middleware nem é montado. Para liberar um frontend,
# defina CORS_ALLOWED_ORIGINS com a lista de origens separadas por vírgula (evite '*').
allowed_origins = ENV.fetch('CORS_ALLOWED_ORIGINS', '').split(',').map(&:strip).reject(&:empty?)

if allowed_origins.any?
  Rails.application.config.middleware.insert_before 0, Rack::Cors do
    allow do
      origins(*allowed_origins)
      resource '*',
               headers: :any,
               methods: %i[get post put patch delete options head],
               expose: ['Content-Disposition']
    end
  end
end
