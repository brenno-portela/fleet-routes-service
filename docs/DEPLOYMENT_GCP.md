# Deploy em staging no GCP (Cloud Run + Cloud SQL)

Runbook do `fleet-routes-service`. Os valores entre `MAIÚSCULAS` são **placeholders**: ainda não foram definidos
(região, instância do Cloud SQL, nomes de secrets etc.). Preencha antes de executar qualquer comando.

## 1. Desenho

- **Cloud Run privado** (`--no-allow-unauthenticated`): só o gateway do novo sistema chama a API, de servidor para servidor.
- **Cloud SQL para PostgreSQL**, conectado pelo socket Unix que o Cloud Run monta (`--add-cloudsql-instances`).
- **Migrations em um Cloud Run Job separado**, nunca no startup do serviço.
- **Autenticação de serviço**: o gateway envia `Authorization: Bearer <SERVICE_API_TOKEN>`. O Rails não guarda senhas nem valida login de usuário.
- **Headers `X-User-UID` e `X-User-Name`**: repassados pelo gateway e usados na auditoria. Só são confiáveis se o Cloud Run estiver
  privado (IAM restrito ao gateway). Isso é uma **condição de deploy**, não de código.
- Validação de JWT do usuário fica para uma PR futura (junto com o app Android).
- Premissa não confirmada: o Realtime Database do Firebase continua por enquanto. Este deploy não muda a fonte de dados.

## 2. Variáveis de ambiente

| Variável | Obrigatória | Origem | Observação |
|---|---|---|---|
| `RAILS_ENV` | sim | env | `production` (ou `staging`; os dois usam PostgreSQL, `eager_load` e log em stdout) |
| `SECRET_KEY_BASE` | sim | Secret Manager | Gerar com `bundle exec rails secret`/`ruby -rsecurerandom -e 'puts SecureRandom.hex(64)'` |
| `DATABASE_URL` | sim | Secret Manager | Contém a senha do banco. Formato abaixo |
| `SERVICE_API_TOKEN` | sim | Secret Manager | Sem ele, a API responde `401` para tudo (falha fechada) |
| `CORS_ALLOWED_ORIGINS` | não | env | Lista separada por vírgula. Padrão vazio: nenhuma origem liberada. Só defina se um navegador chamar a API direto |
| `PORT` | não | Cloud Run | O Cloud Run injeta; a imagem usa `8080` por padrão |
| `RAILS_MAX_THREADS` | não | env | Tamanho do pool de conexões (padrão 5) |
| `RAILS_LOG_LEVEL` | não | env | Padrão `info` |

`RAILS_LOG_TO_STDOUT=true` já vem definido na imagem.

Formato do `DATABASE_URL` (socket Unix do Cloud SQL):

```
postgres://DB_USER:DB_PASS@/DB_NAME?host=/cloudsql/PROJECT_ID:REGION:SQL_INSTANCE
```

## 3. Build da imagem

```bash
gcloud builds submit --tag REGION-docker.pkg.dev/PROJECT_ID/REPOSITORY/SERVICE_NAME:TAG
```

O `Dockerfile` usa o `Gemfile.lock` (versionado) com `BUNDLE_DEPLOYMENT`: se o lock estiver desatualizado, o build falha.
Se mudar o `Gemfile`, gere o lock de novo, incluindo a plataforma Linux:

```bash
bundle lock --add-platform x86_64-linux
```

## 4. Migrations (Cloud Run Job)

Mesma imagem, mesmos secrets, e também precisa do Cloud SQL conectado:

```bash
gcloud run jobs create SERVICE_NAME-migrate \
  --image REGION-docker.pkg.dev/PROJECT_ID/REPOSITORY/SERVICE_NAME:TAG \
  --region REGION \
  --set-cloudsql-instances PROJECT_ID:REGION:SQL_INSTANCE \
  --set-env-vars RAILS_ENV=production \
  --set-secrets DATABASE_URL=DATABASE_URL_SECRET:latest,SECRET_KEY_BASE=SECRET_KEY_BASE_SECRET:latest \
  --command bundle --args exec,rake,db:migrate

gcloud run jobs execute SERVICE_NAME-migrate --region REGION --wait
```

Use só `db:migrate`. O projeto não tem `db/schema.rb`; não rode `db:schema:load`. A cada nova versão com migrations,
atualize a imagem do job (`gcloud run jobs update ... --image`) e execute-o **antes** de publicar o serviço.

## 5. Serviço (Cloud Run)

```bash
gcloud run deploy SERVICE_NAME \
  --image REGION-docker.pkg.dev/PROJECT_ID/REPOSITORY/SERVICE_NAME:TAG \
  --region REGION \
  --no-allow-unauthenticated \
  --add-cloudsql-instances PROJECT_ID:REGION:SQL_INSTANCE \
  --set-env-vars RAILS_ENV=production,CORS_ALLOWED_ORIGINS=ORIGENS_PERMITIDAS \
  --set-secrets DATABASE_URL=DATABASE_URL_SECRET:latest,SERVICE_API_TOKEN=SERVICE_API_TOKEN_SECRET:latest,SECRET_KEY_BASE=SECRET_KEY_BASE_SECRET:latest
```

`SERVICE_API_TOKEN` e `SECRET_KEY_BASE` ficam no Secret Manager; não coloque os valores em texto no comando.

### Acesso (IAM)

- A conta de serviço do gateway precisa de `roles/run.invoker` neste serviço:
  `gcloud run services add-iam-policy-binding SERVICE_NAME --region REGION --member serviceAccount:GATEWAY_SERVICE_ACCOUNT --role roles/run.invoker`
- A conta de serviço de execução do Cloud Run (serviço e job) precisa de `roles/cloudsql.client` e de
  `roles/secretmanager.secretAccessor` nos secrets usados.

### Probe

- `GET /up` como **startup probe** (porta 8080). Ele roda `SELECT 1`: `200` com o banco disponível, `503` sem.
- **Não** configure liveness probe HTTP em `/up`: se o banco cair, a liveness reiniciaria todas as instâncias sem resolver nada.
- A flag `--startup-probe` do `gcloud run deploy` depende da versão do gcloud; se não estiver disponível, configure o probe
  pelo YAML do serviço (`gcloud run services replace`).

## 6. Verificação pós-deploy

Com um token de identidade do gateway (o serviço é privado):

```bash
TOKEN=$(gcloud auth print-identity-token)
curl -H "Authorization: Bearer $TOKEN" https://SERVICE_URL/up
```

Atenção: no Cloud Run privado, o header `Authorization` é consumido pelo IAM (token de identidade). Se o gateway precisar
enviar o `SERVICE_API_TOKEN` na mesma requisição, use um header alternativo para o IAM
(`X-Serverless-Authorization`) ou valide em um passo à parte. **Decisão pendente**: hoje o Rails lê o token de
`Authorization: Bearer`. Confirmar com quem implementa o gateway antes do primeiro deploy.

## 7. Pendências antes de fechar o runbook

- [ ] Definir `PROJECT_ID`, `REGION`, `SERVICE_NAME`, `SQL_INSTANCE`, `DB_NAME`, `DB_USER`, `REPOSITORY` e nomes dos secrets.
- [x] Padrão de `CORS_ALLOWED_ORIGINS` decidido: vazio (nenhuma origem liberada).
- [ ] Definir como o gateway envia o token de serviço junto com o token de identidade do Cloud Run (ver seção 6).
- [ ] Confirmar que o Realtime Database do Firebase continua como fonte de dados nesta etapa.
