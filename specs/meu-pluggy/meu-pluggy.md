# Especificação Permanente — Integração Meu Pluggy (BYOC)

> **Capability:** `meu-pluggy`  
> **Modelo:** BYOC (Bring Your Own Credentials) — Opcional, Multi-tenant, Privado  
> **Decisões:** `DEC-PLG-001` a `DEC-PLG-018`

---

## 1. Visão Geral e Fluxo Funcional

O usuário conecta suas instituições financeiras diretamente no portal oficial do Meu Pluggy (`https://meu.pluggy.ai`), gera suas credenciais de API (`Client ID` e `Client Secret`) no Dashboard da Pluggy (`https://dashboard.pluggy.ai`) com o conector `MeuPluggy` ativo e cadastra essas credenciais e `Item IDs` individualmente no BigDev.Z Finance em **Configurações → Integrações → Meu Pluggy**.

O BigDev.Z Finance nunca recebe senhas bancárias, nunca inicia pagamentos/Pix e não altera o saldo interno automaticamente: saldos são exibidos como referência bancária e transações importadas entram em uma **Caixa de Entrada Financeira** para **conciliação manual assistida**.

---

## 2. Critérios de Aceite Numerados (`AC-PLG-001` a `AC-PLG-020`)

- **AC-PLG-001 [Integração Opcional]:** O sistema permanece 100% funcional para usuários sem configuração do Meu Pluggy.
- **AC-PLG-002 [Guia de Configuração]:** A tela *Configurações → Integrações → Meu Pluggy* apresenta explicação clara, links externos oficiais (`meu.pluggy.ai`, `dashboard.pluggy.ai`, `meu.pluggy.ai/api-guide`) e passo a passo para obtenção de `Client ID`, `Client Secret` e `Item IDs`.
- **AC-PLG-003 [Validação de Credenciais]:** Ao informar `Client ID` e `Client Secret`, o backend valida via `POST https://api.pluggy.ai/auth` antes de persistir; credenciais inválidas retornam erro `422` amigável sem salvar.
- **AC-PLG-004 [Armazenamento Criptografado]:** `client_id` e `client_secret` são persistidos criptografados em repouso com chave dedicada `PLUGGY_ENCRYPTION_KEY` versionada (`DEC-PLG-021`, substituindo `APP_KEY`), nunca retornados em respostas da API após salvos e nunca logados.
- **AC-PLG-005 [Isolamento por Usuário e Tenant]:** Credenciais, tokens em cache e `Item IDs` pertencem exclusivamente ao `user_id` proprietário. Nenhum outro usuário (mesmo no mesmo espaço `PJ`) pode visualizar, editar ou usar credenciais alheias.
- **AC-PLG-006 [Rotação e Exclusão Segura]:** O usuário pode substituir suas credenciais, desativar a integração (pausando jobs) ou excluí-la permanentemente (removendo credenciais/itens e invalidando cache de token), preservando transações já conciliadas.
- **AC-PLG-007 [Cadastro de Item IDs]:** O usuário pode cadastrar múltiplos `Item IDs` (respeitando o limite do Meu Pluggy, ex: até 5 conexões), validando via `GET /items/{id}` e exibindo instituição, status e `consentExpiresAt`.
- **AC-PLG-008 [Tratamento de Consentimento Expirado]:** Itens com `LOGIN_ERROR` / `USER_AUTHORIZATION_EXPIRED` ou `consentExpiresAt` expirado exibem alerta visual orientando o usuário a reautorizar diretamente no Meu Pluggy.
- **AC-PLG-009 [Consulta de Contas Externas]:** Para cada `Item ID` válido, o backend consulta `GET /accounts?itemId={itemId}` listando contas elegíveis (corrente/poupança `BANK`).
- **AC-PLG-010 [Vinculação Segura de Contas]:** O usuário pode vincular uma conta externa a uma `Account` interna existente (ou criar uma nova `Account`) em um `Space` onde possua permissão (`administrador` ou `financeiro`).
- **AC-PLG-011 [Importação de Saldos como Referência]:** O saldo externo (`external_balance_cents`) é gravado apenas como referência comparativa ("Saldo no Banco" vs. "Saldo no Finance" + divergência + timestamp), sem modificar `opening_balance_cents` nem gerar `AccountMovement`.
- **AC-PLG-012 [Importação Inicial e Incremental de Transações]:** Na primeira importação, o usuário escolhe o período inicial; nas seguintes, a importação é incremental com janela de sobreposição (ex: 3 dias antes do último checkpoint) e paginação completa por cursor, avançando o cursor somente após persistência bem-sucedida.
- **AC-PLG-013 [Caixa de Entrada Financeira]:** Transações importadas entram com status `pending` em uma Caixa de Entrada filtrável por espaço PF/PJ, conta, período e status, sem afetar o saldo interno até a conciliação.
- **AC-PLG-014 [Conciliação Manual Assistida]:** O usuário pode conciliar cada item pendente como: vincular a `Payable`, vincular a `Installment`, vincular a `AccountMovement` existente, criar lançamento avulso, conciliar/criar transferência PF/PJ ou ignorar.
- **AC-PLG-015 [Transferências PF/PJ no MVP]:** A conciliação permite vincular transferência existente ou criar nova transferência intra-space/cross-space via `TransferFunds`, além de associar os dois lados importados (débito origem + crédito destino) à mesma transferência sem duplicar receita/despesa.
- **AC-PLG-016 [Deduplicação Persistente]:** A deduplicação garante unicidade por identidade externa persistente (`pluggy_transaction_id`), sobrevive à exclusão/reconexão de credenciais ou troca de `Item ID`, e alerta sobre possíveis duplicidades com histórico OFX/manual.
- **AC-PLG-017 [Respeito a Períodos Fechados e Idempotência]:** Toda ação de conciliação respeita `Space::ensureDateNotClosed()`, exige `Idempotency-Key` e executa em `DB::transaction` com `lockForUpdate()`.
- **AC-PLG-018 [Importação Periódica e Rate Limits]:** O `scheduler` executa importação periódica (6h/12h) com `Cache::lock` por conexão, backoff em HTTP `429` (`Retry-After`) e cache de `apiKey` por usuário/conexão.
- **AC-PLG-019 [Importar Agora sem Promessa Irreal]:** O botão "Importar agora" consulta dados já disponíveis na API Pluggy com cooldown mínimo, informando claramente que a atualização bancária ocorre automaticamente a cada ~24h na Pluggy.
- **AC-PLG-020 [Histórico de Sincronizações]:** O usuário visualiza o log das últimas sincronizações (data, gatilho, contas atualizadas, transações importadas e eventuais erros sanitizados).
