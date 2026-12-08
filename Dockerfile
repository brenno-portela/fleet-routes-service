# Imagem de staging/produção (Cloud Run). Multi-stage: compila as gems no estágio build e copia só o resultado.
ARG RUBY_VERSION=3.3

# ---------- build ----------
FROM ruby:${RUBY_VERSION}-slim AS build

# Variáveis de ambiente (e não `bundle config --local`): valem no build e no runtime.
# `bundle config set --local` gravaria .bundle/config no diretório do build, que não vai para a imagem final.
ENV BUNDLE_WITHOUT="development:test" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle"

RUN apt-get update -qq && \
    apt-get install -y --no-install-recommends build-essential libpq-dev git && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY Gemfile Gemfile.lock ./

# Usa o Bundler registrado no lock (BUNDLED WITHOUT) e, com BUNDLE_DEPLOYMENT, falha se o lock estiver desatualizado
RUN gem install bundler -v "$(tail -n 1 Gemfile.lock | tr -d ' ')" --no-document && \
    bundle install --jobs 4 --retry 3 && \
    rm -rf "${BUNDLE_PATH}"/ruby/*/cache "${BUNDLE_PATH}"/ruby/*/bundler/gems/*/.git

# ---------- runtime ----------
FROM ruby:${RUBY_VERSION}-slim AS runtime

ENV BUNDLE_WITHOUT="development:test" \
    BUNDLE_DEPLOYMENT="1" \
    BUNDLE_PATH="/usr/local/bundle" \
    RAILS_ENV=production \
    RAILS_LOG_TO_STDOUT=true \
    PORT=8080

# Só a biblioteca de execução do PostgreSQL (sem sqlite3 e sem curl: o Cloud Run checa por HTTP)
RUN apt-get update -qq && \
    apt-get install -y --no-install-recommends libpq5 && \
    rm -rf /var/lib/apt/lists/* && \
    groupadd --system rails && \
    useradd --system --gid rails --create-home --shell /usr/sbin/nologin rails

WORKDIR /app

COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --chown=rails:rails . .

# O repositório não tem log/ nem tmp/: o Puma e o Rails precisam gravar em tmp/
RUN mkdir -p log tmp && chown -R rails:rails log tmp

USER rails

EXPOSE 8080

# Forma `sh -c` para expandir $PORT (o Cloud Run injeta a variável)
CMD ["sh", "-c", "bundle exec puma -b tcp://0.0.0.0:${PORT:-8080}"]
