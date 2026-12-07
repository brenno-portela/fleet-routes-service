# Testes automáticos com GitHub Actions

Este guia explica como os testes do projeto rodam automaticamente no GitHub, como ler os resultados e como fazer ajustes no pipeline.

---

## 1. O que é e por que usamos

**GitHub Actions** é o serviço de automação do GitHub. A cada push, ele liga uma máquina virtual Linux temporária, baixa o código, instala o Ruby e as gems e roda os testes. No fim, mostra se passou (✅) ou falhou (❌).

Isso se chama **CI** (Integração Contínua). As vantagens:

* Não é preciso ter Ruby instalado na sua máquina para saber se os testes passam.
* Todo push e todo Pull Request é verificado, então erros aparecem cedo.
* O ambiente é sempre limpo e igual, o que evita o "na minha máquina funciona".

---

## 2. Arquivos envolvidos

| Arquivo | Para que serve |
|---|---|
| `.github/workflows/ci.yml` | Define o pipeline: quando roda e quais passos executa. O GitHub lê automaticamente qualquer `.yml` dentro de `.github/workflows/`. |
| `.ruby-version` | Versão do Ruby usada no CI (e por gerenciadores como rbenv/asdf na sua máquina). |
| `Gemfile` | Lista de gems que o `bundle install` instala. |
| `Rakefile` | Define a tarefa `rake test`, que roda todos os arquivos `test/**/*_test.rb`. |
| `test/test_helper.rb` | Prepara o ambiente de teste: carrega o Rails e cria o banco SQLite em memória. |

---

## 3. O workflow, parte por parte

### Quando ele roda

```yaml
on:
  push:
  pull_request:
  workflow_dispatch:
```

* `push`: a cada push, em qualquer branch.
* `pull_request`: quando um PR é aberto ou recebe novos commits.
* `workflow_dispatch`: permite rodar manualmente pelo botão **Run workflow** (ver seção 5).

### Cancelamento de execuções antigas

```yaml
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
```

Se você fizer dois pushes seguidos na mesma branch, a execução do primeiro é cancelada, porque só interessa o resultado do código mais recente.

### Os jobs

O workflow tem dois **jobs**, que rodam em paralelo, cada um em sua própria máquina:

#### `test` — Testes (Minitest)

| Passo | O que faz |
|---|---|
| `actions/checkout@v4` | Baixa o código do repositório para a máquina virtual. |
| `ruby/setup-ruby@v1` | Instala o Ruby da versão em `.ruby-version` e, com `bundler-cache: true`, roda `bundle install` e guarda as gems em cache. Nas próximas execuções a instalação fica bem mais rápida. |
| `bundle exec rake test` | Roda a suíte completa. Se qualquer teste falhar, o job fica vermelho. |

#### `lint` — Estilo de código (RuboCop)

Roda o RuboCop com as regras do `.rubocop.yml`. As ofensas aparecem como anotações diretamente nos arquivos, na aba **Files changed** do PR.

Esse job é **obrigatório**: qualquer ofensa do RuboCop deixa o pipeline vermelho, assim como um teste falhando. O GitHub mostra no máximo 10 anotações por etapa; a lista completa fica no log do passo **Rodar o RuboCop**.

Os limites de `Metrics/*` no `.rubocop.yml` foram ajustados ao maior valor atual em `app/` (`Routes::UpdateAssignment` e `Routes::ReportBuilder`). Testes e migrations ficam fora dessas métricas. Ao refatorar esses serviços, reduza os limites.

---

## 4. Como ver os resultados

1. Abra o repositório no GitHub.
2. Clique na aba **Actions**.
3. Na lista, cada linha é uma execução. Ela mostra a mensagem do commit, a branch e o status:
   * 🟡 amarelo girando: em execução
   * ✅ verde: tudo passou
   * ❌ vermelho: algo falhou
4. Clique na execução e depois no job (**Testes (Minitest)**) para ver o log.
5. Expanda o passo **Rodar a suíte de testes** para ver a saída do Minitest.

O status também aparece ao lado do commit na página inicial do repositório e na parte de baixo de cada Pull Request.

### Lendo a saída do Minitest

No final do log aparece um resumo neste formato (os números são ilustrativos):

```
135 runs, 300 assertions, 0 failures, 0 errors, 0 skips
```

* **runs**: quantidade de testes executados.
* **assertions**: quantidade de verificações (`assert_*`) feitas dentro deles.

* **failures**: o teste rodou, mas um `assert` não bateu (o resultado foi diferente do esperado).
* **errors**: o teste quebrou com uma exceção antes de terminar (por exemplo, `NoMethodError`).
* **skips**: testes marcados para serem pulados.

Para cada falha, o log mostra o nome do teste, o arquivo e a linha. Exemplo:

```
RouteTest#test_requires_mandatory_fields [test/models/route_test.rb:28]:
Expected ["can't be blank"] to include "não pode ficar em branco".
```

Isso indica onde procurar: `test/models/route_test.rb`, linha 28.

---

## 5. Tarefas comuns

### Rodar os testes manualmente, sem fazer push

**Actions** → **CI** (na barra lateral) → botão **Run workflow** → escolha a branch → **Run workflow**.

### Rodar de novo uma execução que falhou

Abra a execução e clique em **Re-run jobs** → **Re-run failed jobs** (só os que falharam) ou **Re-run all jobs**. Útil quando a falha foi algo passageiro, como instabilidade de rede ao baixar gems.

### Trocar a versão do Ruby

Edite o `.ruby-version` (ex.: `3.4`) e faça push. O CI passa a usar a nova versão. O `Gemfile` exige Ruby `>= 3.2`.

### Testar em várias versões do Ruby ao mesmo tempo

Troque o job `test` por uma **matriz**:

```yaml
  test:
    name: Testes (Ruby ${{ matrix.ruby }})
    runs-on: ubuntu-latest
    strategy:
      matrix:
        ruby: ['3.2', '3.3']
    steps:
      - uses: actions/checkout@v4
      - uses: ruby/setup-ruby@v1
        with:
          ruby-version: ${{ matrix.ruby }}
          bundler-cache: true
      - run: bundle exec rake test
```

### Impedir merge na `main` com testes falhando

No GitHub: **Settings** → **Branches** → **Add branch ruleset** (ou *branch protection rule*) para a `main` → marque **Require status checks to pass** e selecione **Testes (Minitest)**. A partir daí, o botão de merge do PR só fica liberado com o CI verde.

### Receber aviso quando o CI falha

Por padrão o GitHub envia e-mail para quem fez o push quando uma execução falha. Isso é configurável em **Settings** (do seu perfil) → **Notifications** → **Actions**.

---

## 6. Rodando o mesmo processo na sua máquina

O CI apenas automatiza estes comandos, que funcionam em qualquer máquina com Ruby:

```bash
bundle install
bundle exec rake test        # testes
bundle exec rubocop          # estilo
```

Para rodar um único arquivo ou um único teste:

```bash
bundle exec ruby -Ilib:app:test test/models/route_test.rb
bundle exec ruby -Ilib:app:test test/models/route_test.rb -n test_requires_mandatory_fields
```

---

## 7. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| Falha no passo **Instalar Ruby e gems** | Gem incompatível com a versão do Ruby, ou erro de rede | Leia o log do passo; se for rede, use **Re-run jobs**. |
| Testes passam localmente mas falham no CI | Diferença de versão de Ruby/gems, fuso horário ou dependência de arquivo que não foi commitado | Compare a versão do Ruby; confira com `git status` se todos os arquivos foram commitados. |
| O workflow nem aparece na aba Actions | O `ci.yml` não está em `.github/workflows/` ou tem erro de sintaxe YAML | Confira o caminho e a indentação (YAML usa espaços, nunca tab). |
| Execução fica em "Queued" por muito tempo | Fila de máquinas do GitHub ou cota de minutos esgotada | Aguarde; em repositório privado, confira a cota em **Settings** → **Billing**. |

---

## 8. Custo

* **Repositório público**: GitHub Actions é gratuito e ilimitado.
* **Repositório privado**: existe uma cota mensal gratuita de minutos (varia com o plano da conta). Este pipeline leva poucos minutos por execução, então a cota costuma ser suficiente para uso normal.

---

## 9. Sobre o `Gemfile.lock`

O `Gemfile.lock` registra as versões exatas de cada gem instalada. Hoje ele **não está commitado**, então cada execução do CI resolve as versões mais recentes permitidas pelo `Gemfile`. Isso funciona, mas uma gem nova pode mudar comportamento sem aviso.

Recomendado: na primeira vez que rodar `bundle install` numa máquina com Ruby, faça o commit do `Gemfile.lock` gerado. Para que ele funcione tanto no Windows quanto no Linux do CI, rode antes do commit:

```bash
bundle lock --add-platform x86_64-linux
```

---

## Links úteis

* Documentação do GitHub Actions: https://docs.github.com/actions
* Action `ruby/setup-ruby`: https://github.com/ruby/setup-ruby
* Sintaxe de workflows: https://docs.github.com/actions/using-workflows/workflow-syntax-for-github-actions
