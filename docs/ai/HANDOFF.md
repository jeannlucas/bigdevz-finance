# Handoff Operacional — BigDev.Z Finance

> **Data/Hora:** 2026-12-26 (UTC-03:00)  
> **Branch Atual:** `dev` (local)  
> **Worktree:** `.worktrees/fix-telas-web`  
> **Status:** EM ANDAMENTO, só no ambiente local (produção segue na versão anterior)

---


## CONTINUAR DAQUI (passagem de 2026-12-26)

**Onde:** esta pasta (`.worktrees/fix-telas-web`), branch `dev`. O trabalho foi commitado em `fix/pluggy-simulacao-local` e integrado na `dev` local em 2026-12-27, sem push. Continue nesta pasta; as quatro imagens de `prints/homologacao/` alteradas ficaram fora do commit de propósito. Sem `stash`, `reset` ou descarte.

**Autorizações:** commit e merge na `dev` local já feitos. A v2.4.0 (`5b171ea`, PR 36) foi publicada em 2026-12-28 e conferida: site, API e migrations corretos. Novos commits, push e deploy dependem de OK próprio. Os nomes de arquivo e o detalhe de cada parte estão na seção seguinte.

**Ambiente local**
- Grupo Docker `finance-dev` (API em `127.0.0.1:8000`). Religar: `docker start finance-postgres-dev finance-api-dev finance-scheduler-dev`.
- Só se precisar recriar os containers: `.local-dev/recriar-demo.sh`. A pasta `.local-dev` fica fora do Git e nunca deve ser commitada. A chave de demonstração muda na primeira vez: a conexão simulada do banco e as notificações locais precisam ser refeitas; os lançamentos continuam.
- App, em `apps/mobile`: `flutter build web --dart-define=API_BASE_URL=http://127.0.0.1:8000/api` e depois `python3 -m http.server 8095 --bind 127.0.0.1 --directory build/web`. Abrir `http://localhost:8095`.
- Login fictício: constantes do `DatabaseSeeder.php`.

**Testes**
- API: em `apps/api`, `../../.local-dev/testar-api.sh` (cria e apaga um banco descartável; inclui Pint). Último resultado: 294 aprovados.
- App: em `apps/mobile`, `flutter analyze` e `flutter test`. Último resultado: 479 aprovados.
- `scripts/check.sh` completo ainda não foi executado; é obrigatório antes de push.

**Próximos passos, em ordem**
1. Publicar a v2.4.1, em preparo na branch `fix/deploy-dependencias-config`: a publicação passa a atualizar bibliotecas e configuração sozinha (seção 3.2 do roteiro). A falha de entrada da v2.4.0 foi contornada em produção com `config:cache` em 2026-12-28; as bibliotecas do servidor continuam antigas até lá.
2. Concluir a [lista da seção 3.3](../operations/production-deployment.md): proteções do site, e-mail de recuperação, celular real e ícones.
3. Ligar o Pluggy em produção e testar com um banco real.
4. Ideias aprovadas para depois: confirmar várias de uma vez, transferências, lembrar categoria, desfazer, cartão. Sugestão ainda não pedida: botão para remover o acesso de alguém.

**Outros projetos, também sem commit:** ajustes de Docker em `ebs-compras` (`docker-compose.yml`), `meiomedico-pamella` (`docker-compose.yml` e uma linha em `scripts/verify-local-modules-e2e.mjs`; o resto do diff é anterior) e `delro-imports` (dois documentos).

**Ao parar:** atualize esta seção com o que mudou, para o próximo agente retomar.

---

## Conferência com o banco, categorias e gráficos (2026-12-26)

- **Estado:** pronto e validado só no ambiente local, na branch `fix/pluggy-simulacao-local`.
- **Conferência:** "Conferir com o banco" abre a fila do Pluggy quando o espaço tem conta vinculada e o convite para conectar um banco quando não tem. Sugere lançamento repetido (±3 dias), conta a pagar ou parcela a receber (±7 dias), cada uma uma única vez. Um cartão por conta do banco filtra a fila (`account_id`); a grade mostra 3, 2 ou 1 por linha conforme a largura.
- **Conexão:** o período escolhido vai em `import_from_date`/`dateFrom`. Conta criada no assistente recebe, na primeira importação, saldo inicial = saldo do banco menos o importado (`pluggy_account_links.set_opening_balance`, migração nova).
- **Decisões:** receita não tem campo de pagador, então o nome vira a descrição; a sobreposição incremental passou de 3 para 30 dias, porque o identificador da transação já evita repetição.
- **Categorias:** catálogo ampliado, busca, ícone sugerido pelo nome e "Revisar ícones" com prévia. Categorias padrão não são alteradas.
- **Gráficos:** `fl_chart` (MIT) na previsão de saldo e no resultado do mês.
- **Notificações:** Web Push (`minishlink/web-push`, MIT). `notifications:send` roda de hora em hora, das 8h às 21h (Brasília), com no máximo um aviso por execução e sem repetir (`push_deliveries`): resumo de contas por dia, movimentos novos do banco e conexão com problema. Texto sem valores nem nomes. As chaves são criadas no primeiro uso, com a privada cifrada por `APP_KEY`: trocar `APP_KEY` obriga a ativar os aparelhos de novo.
- **Instalação:** convite único após o login no celular; um toque no Android (`beforeinstallprompt`) e orientação no iPhone, que não permite instalar por botão. A notificação no iPhone exige o app instalado.
- **Defeito corrigido:** `pluggy:sync-scheduled` consultava coluna inexistente e usava fila sem processador; a importação automática nunca rodava. Agora executa direto no agendador.
- **Segurança:** `Space::roleFor` devolvia administrador a qualquer pessoa logada em espaço PF; as rotas do Pluggy, que não passam por `space()`, liam e alteravam movimentos alheios. Corrigido (`ROLE_NONE`) e coberto por `SpaceIsolationTest`, que percorre todas as rotas de espaço. Não estava em `main`. `composer audit` sem alertas após a atualização. A API envia cabeçalhos de proteção; o site leva a CSP no `index.html`. **No deploy:** importar `infra/caddy/security-headers.caddy` no bloco do site.
- **Sessão:** no navegador, sai após 30 minutos sem uso, com aviso um minuto antes (`IdleGuard`); o servidor recusa após 35. App instalado no celular: 30 dias sem uso (`idle_minutes` no token).
- **OFX removido (2026-12-26):** rotas, leitor, motor de lote, telas e testes. `reconciled_transactions` e os lançamentos já conciliados ficam intactos.
- **Acesso de outras pessoas:** o dono (`users.is_owner`, definido por `php artisan user:owner <email>` depois do deploy) libera o acesso em Configurações > Pessoas com acesso. A senha provisória vale 7 dias, aparece uma vez e precisa ser trocada no primeiro acesso (`GuardAccountAccess`). O dono só gera outra enquanto a pessoa não criou a dela, para não abrir os dados de ninguém. A lista mostra só último login e último uso.
- **Validações:** 294 testes da API, 479 do app (menos que antes pela saída dos testes de OFX), Pint e análise sem erros; fluxo completo pela tela com dados simulados.
- **Após o deploy, fazer sem esperar novo lembrete:** lista em [`production-deployment.md`, seção 3.3](../operations/production-deployment.md); o primeiro item é definir o dono com `user:owner`.
- **Pendências:** notificação e instalação em celular real só após publicar; Pluggy real nunca testado; `scripts/check.sh` completo ainda não executado neste conjunto; confirmar várias de uma vez, transferências, lembrar categoria, desfazer e cartão.

## Etapas 2 e 3 do redesenho: Início e listas (2026-12-23)

- **Estado:** implementado no worktree `.worktrees/fix-telas-web`, branch `feature/inicio-e-listas`, a partir de `69ffb62`. Sem commit; commit, push e PR exigem autorização própria.
- **Telas:** Início, Extrato, Contas, A pagar e A receber redesenhados. A pagar e A receber usam a base única `lib/ui/financial/financial_agenda_page.dart`.
- **API:** previsão diária, resultado mensal e categorias do mês no resumo (`SpaceOverview`); `due_from`/`due_to` nas listas. Sem migração.
- **Defeitos corrigidos:** "Selecionar todas" marcava contas fora da tela; o aviso de vencidas contava contas ainda não vencidas ao avançar o mês.
- **Critérios:** AC-FIN-042 a 045 e AC-UI-030 a 040; AC-UI-009, 013 e 014 atualizados.
- **Validação:** 443 testes do app, 262 da API, 15 de domínio, analyze, Pint, formatação e testes de infraestrutura, executados por partes. Telas conferidas no navegador em computador, celular e tema escuro.
- **Bigdevz Central:** sem impacto; mudança interna de interface e leitura.
- **Pendências:** `make check` em execução única antes de qualquer push; `integration_test/` teve textos atualizados, mas não foi executado (exige dispositivo). Publicar a API antes do web: o Início novo depende dos campos novos do resumo.

## 1. O que foi feito nesta sessão
- **Consulta Assistida de Cotação de Mercado na Carteira Wise (`AC-WISE-010` / `PEND-014`):**
  - **Backend (Laravel):**
    - Rota `GET /api/spaces/{space}/accounts/{account}/wise/currencies/{currency}/market-rate` registrada em `apps/api/routes/api.php`.
    - Método `marketRate` no `WiseWalletController.php` consumindo AwesomeAPI comercial, com validação de moeda suportada, timeout de 5 segundos e cache local de 15 minutos (`wise:market_rate:{currency}`).
    - Testes de Feature em `WiseWalletTest.php` cobrindo sucesso com cache e tratamento gracioso de falha na API externa.
  - **Frontend (Flutter Web & Mobile):**
    - Modelo `WiseMarketRate` em `wise_currency.dart`.
    - Integração no `AccountsRepository.fetchWiseMarketRate`.
    - Botão "Buscar cotação de mercado" com indicador de progresso e preenchimento assistido no modal de cotação (`wise_wallet_panel.dart`).
    - Testes unitários e de widget em `wise_dashboard_test.dart` e `wise_wallet_panel_test.dart`.
  - **Documentação e Specs:**
    - Critério `AC-WISE-010` formalizado em `specs/carteira-wise/carteira-wise.md`.
    - Pendência `PEND-014` registrada em `docs/melhorias-e-pendencias.md`.
- **Quality Gate & Backpressure Determinístico:**
  - Suíte completa `./scripts/check.sh --full` aprovada com 100% de sucesso localmente (15 testes PHP domínio, Pint limpo, Dart format/analyze limpos, 398 testes Flutter e 234 testes Laravel com PostgreSQL real).
- **Ciclo Canônico de Governança Git e Deploy na VPS:**
  - Branch de trabalho mesclada na `dev` local (`0ca8351` e `d412080`).
  - Push da branch `dev` para `origin/dev` com barreira pré-push aprovada.
  - Pull Request #30 aberto de `dev` para `main` e aprovado com CI 100% verde (`mobile` e `api`).
  - Merge commit auditado executado na `main` (`ac31d8dc99ac74a24cb5a93fafcaf84158f4fb98`).
  - Tag SemVer anotada `v2.2.0` criada e publicada.
  - Workflow de deploy na VPS (`Production Deploy (VPS)`) concluído com 100% de sucesso (`success`).
  - Barreira dupla de release e healthcheck validados ao vivo em `https://finance.bigdevz.com/api/health` (revisão `ac31d8d...`, latência 14.8ms).

---

## 2. Onde paramos exatamente
- **Release:** `v2.2.0` implantada com sucesso em produção na VPS.
- **Branch/Commit:** `dev` em paridade com `origin/dev` (`d412080`) e `main` em paridade com `origin/main` (`ac31d8d`, tag `v2.2.0`).
- **Worktree:** O worktree temporário `.worktrees/feature-cotacao-mercado-wise` e a branch `feature/cotacao-mercado-wise` foram devidamente removidos.

---

## 3. Próximos Passos Imediatos (Para a próxima sessão)
1. **Passo 1:** Consultar `docs/melhorias-e-pendencias.md` para eleger a próxima pendência ou funcionalidade.
2. **Passo 2:** Sincronizar a branch `dev` com `git pull --rebase` antes de criar nova branch de trabalho.
3. **Passo 3:** Iniciar a tarefa em novo Git Worktree isolado.

---

## 4. Comando exato para retomar
```bash
git status && git log -n 3 --oneline
```

---

## 5. Bloqueios ou Alertas de Atenção
- Nenhum bloqueio. O ambiente de produção encontra-se íntegro e validado na versão `v2.2.0`.

---

## Continuidade: redesenho e Meu Pluggy na `dev` local (2026-12-26)

- **Estado:** `feature/inicio-e-listas` e `feature/meu-pluggy` integradas à `dev` local. Sem push; o envio à `dev` remota depende de Jeann.
- **Conflitos:** Configurações ficou só com "Instituições Financeiras" e "Integrações". Previsão de saldo e Conferir com o banco (OFX) seguem no menu.
- **OFX:** a branch do Pluggy desativava o atalho por descontinuação. A função segue ativa pelo menu; decidir se e quando desativar.
- **Migrations novas:** `create_pluggy_byoc_tables`, `create_financial_institutions_table` e `add_is_direct_income_to_agreements`.
- **Meu Pluggy:** desligado por padrão (`PLUGGY_ENABLED=false`), aprovado só para uso individual.

---

## Continuidade: correções das telas web (2026-12-23)

- **Estado:** integradas à `dev` pelo PR 35 (`3b56893`). Ainda não publicadas em produção (v2.3.0).
- **Escopo:** AC-UI-018 a AC-UI-022, AC-FIN-038 e `make seed`.
- **Validação:** 409 testes Flutter, 247 da API, 15 de domínio, Pint, análise, formatação, 6 scripts de infraestrutura e navegação no web local com dados fictícios.
- **Meu Pluggy:** preservado na branch local `feature/meu-pluggy` (`5aa9471`), sem push.
- **Pendências:** o card "Valores a informar" do Dashboard ainda conta todas as ocorrências futuras. O commit local de logos `40627bb` não está nesta branch.
- **Próxima ação:** promoção `dev` → `main` e tag, quando Jeann Lucas pedir.

---

## Continuidade: lançamento rápido (2026-12-23)

- **Estado:** concluído no worktree `.worktrees/fix-telas-web`, branch `feature/lancamento-rapido`, a partir da `dev` (`3b56893`), com commit local (`59e2758`). Push adiado por decisão de Jeann.
- **Escopo:** AC-FIN-039, AC-FIN-040, AC-UI-023 e AC-UI-024.
- **Migration:** `agreements.is_direct_income` (booleano, padrão falso, reversível). API e web devem ser publicadas juntas.
- **Marca:** logo nova trazida da `dev` local (`40627bb` → `cf3a09c`), com teal claro em fundos escuros e marca-d'água mais discreta.
- **Validação:** 416 testes Flutter, 252 da API, 15 de domínio, Pint, análise, formatação, 6 scripts de infraestrutura e uso no web local com dados fictícios. `make check` completo aprovado.
- **Central:** sem impacto administrativo; mudança interna de lançamento.
- **Pendências:** transferência e nova conta bancária ainda fecham sem aviso; o cadastro de conta a receber não envia chave idempotente; grupos 2 (celular) e 3 (clareza) da avaliação de uso.

## Continuidade: menu novo, etapa 1 do redesenho (2026-12-23)

- **Estado:** implementado no worktree `.worktrees/fix-telas-web`, branch `feature/menu-lateral`, a partir de `59e2758`. Commit local `69ffb62`; push e PR exigem autorização própria.
- **Escopo:** AC-FIN-041 e AC-UI-025 a AC-UI-029; AC-UI-016 e AC-UI-020 atualizados.
- **Decisões:** nomes simples (Início, Previsão de saldo, Conferir com o banco); menu estreito mantém o nome sob o ícone; Categorias segue em Configurações.
- **Correção encontrada no caminho:** cadastros cancelados entravam em avisos, "A receber" e contagem de vencidas.
- **Central:** sem impacto administrativo; mudança interna de navegação e avisos.
- **Próximas etapas:** 2, Dashboard (atalhos repetidos com o botão Lançar, "Precisa da sua atenção"); 3, Extrato, A pagar, A receber e Contas (transferência conta como entrada e saída nos totais do Extrato).

---

## Continuidade — CP-01.1.1 (adendo de 2026-12-02)

- **Estado:** revisão independente entregue. Aguardando revisão e aprovação humana. Branch `dev`, HEAD `40627bb0ea0167ea665309b423fa16c15cd539c9`, sem etapa de staging ou commit.
- **Evidência:** [parecer independente](../../specs/meu-pluggy/reviews/CP-01.1.1-CODEX-REPORT.md), com comandos e resultados. CP011-FIND-001 confirmado como P2 preexistente. Recomendação técnica de Gate GREEN para a extração.
- **Próximo checkpoint:** [CP-01.1.2](../../specs/meu-pluggy/reviews/CP-01.1.2-HANDOFF.md), após autorização específica do proprietário.
- **Decisão vigente:** [Alternativa C aprovada](../../specs/meu-pluggy/decisions.md). POC, Gate Operacional OFX, Homologação Individual e Gate Contratual para Convidados bloqueados.
