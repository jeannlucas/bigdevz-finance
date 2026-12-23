# Auditoria Técnica Revisada — Integração Meu Pluggy (BYOC) & Descontinuação OFX

> **Data:** 2026-12-01  
> **Checkpoint:** `CP-00.1`  
> **Veredito:** `CONDITIONAL GO` (condicionado à aprovação humana do roadmap e ao registro da pendência contratual BYOC)  
> **Branch / HEAD inspecionados:** `dev` (`40627bb0ea0167ea665309b423fa16c15cd539c9`)

---

## 1. Resumo Executivo

Esta auditoria revisa a viabilidade técnica, financeira, de segurança e operacional da integração com o **Meu Pluggy** no modelo **BYOC (Bring Your Own Credentials)** combinada à **descontinuação completa do módulo de importação OFX** no **BigDev.Z Finance**.

- **Viabilidade da remoção do OFX:** **Alta e segura.** O parser OFX (`OfxParserService.php`) não utiliza dependências externas, e toda a lógica financeira valiosa está concentrada em `OfxReconciliationController.php` e `ReconciledTransaction.php`, podendo ser extraída sem perda de histórico contábil.
- **Viabilidade do Meu Pluggy BYOC:** **Alta.** O projeto já conta com PostgreSQL 17, `CACHE_STORE=database`, container `scheduler` (`php artisan schedule:work`), criptografia nativa do Laravel (`APP_KEY`) e núcleo financeiro íntegro (`Money` em `int64`, `PayPayable`, `ReceiveInstallment`, `TransferFunds`, `AdjustAccountOpening`).
- **Impacto sobre o núcleo financeiro:** **Nulo (Zero refatoração estrutural).** O núcleo financeiro permanece preservado. A integração atua como camada de entrada (Caixa de Entrada) acoplada a um motor de conciliação independente de fornecedor.
- **BigDev.Z Central:** **Fora do escopo.** Nenhuma alteração necessária.

---

## 2. Validação Documental da Pluggy (`meu.pluggy.ai/api-guide` e `docs.pluggy.ai`)

### 2.1. Endpoints e Mecanismo de Autenticação
- **Base URL:** `https://api.pluggy.ai`
- **`POST /auth`:** Troca `clientId` e `clientSecret` individuais por uma `apiKey` temporária válida por **2 horas**, trafegada via header `X-API-KEY`.
- **`GET /items/{id}`:** Retorna status da conexão (`UPDATING`, `UPDATED`, `LOGIN_ERROR`, `USER_AUTHORIZATION_EXPIRED`), `consentExpiresAt` e `nextAutoSyncAt`.
  - **Restrição do conector `MeuPluggy`:** Itens espelho do Meu Pluggy são atualizados automaticamente a cada **24 horas** pela própria plataforma Pluggy. O endpoint `PATCH /items/{id}` **não suporta** disparo manual de atualização para itens `MeuPluggy`.
- **`GET /accounts?itemId={itemId}` e `GET /accounts/{id}`:** Lista contas vinculadas ao Item e saldos reportados pela instituição.
- **`GET /transactions?accountId={accountId}&from=...&to=...`:** Lista transações com paginação por cursor (`next`, até **500 transações por página**).
- **Webhooks:** Disponíveis na API (`X-Pluggy-Signature`), porém **fora do MVP** por exigirem configuração manual de URL/segredo no Dashboard pelo usuário final; o MVP adota polling agendado e consulta sob demanda.

### 2.2. Separação Crítica de Responsabilidades
| Etapa | Responsável | Limites Aplicáveis |
| :--- | :--- | :--- |
| **Sincronização Banco → Pluggy** | Infraestrutura Pluggy (Open Finance Brasil) | Auto-sync ~24h; limites regulatórios mensais por CPF/CNPJ/instituição: 4 req/mês detalhes da conta, 420 req/mês saldo, 240 req/mês transações recentes (1–6 dias), 4 req/mês transações históricas (7–365 dias). |
| **Importação Pluggy → BigDev.Z Finance** | Backend Laravel (`PluggyHttpClient` / `pluggy:sync`) | Rate limit da API Pluggy: **360 req/min por IP de saída** (HTTP `429` + `Retry-After`). Limite do Meu Pluggy gratuito: **até 5 conexões** por conta pessoal. |

### 2.3. Pendência Contratual Registrada (`DEC-PLG-017` / `DEC-PLG-018`)
Os termos públicos do **Meu Pluggy** destinam a modalidade gratuita estritamente ao **uso pessoal** (leitura das próprias contas) e proíbem o uso comercial para terceiros. Embora o BigDev.Z Finance seja atualmente uma aplicação privada, gratuita e restrita a usuários convidados, o uso BYOC em servidor compartilhado (mesmo IP de saída) exige validação formal futura caso haja abertura a terceiros ou comercialização. Nenhum contato com a Pluggy foi realizado neste checkpoint.

---

## 3. Respostas Diretas ao Proprietário

1. **Podemos remover completamente o OFX sem comprometer o Finance?**  
   Sim. A lógica de parser e upload é isolada (`OfxParserService.php`, `ofx_screen.dart`), enquanto a lógica de conciliação é facilmente extraível e os registros históricos em `reconciled_transactions` e `account_movements` são preservados.
2. **Quais componentes poderão ser reaproveitados?**  
   O algoritmo de sugestão e baixa de `OfxReconciliationController.php`, a tabela `reconciled_transactions`, `PayPayable`, `ReceiveInstallment`, `TransferFunds`, `AdjustAccountOpening`, `Space::ensureDateNotClosed`, `IdempotencyKey`, o container `scheduler` e os componentes visuais de conciliação e catálogo de bancos em Flutter.
3. **Precisaremos alterar o núcleo financeiro?**  
   Não. Nenhuma regra de cálculo (`Money`), liquidação, estorno ou saldo disponível será alterada.
4. **O que acontecerá com os registros anteriormente importados?**  
   Permanecem intactos em `account_movements`, `payables`, `receipts`, `reconciled_transactions` e logs de auditoria. Nenhuma migration histórica será alterada e nenhum dado será apagado.
5. **Como evitaremos duplicidades entre o histórico e o Meu Pluggy?**  
   Por dupla barreira: (a) identidade persistente por origem externa (`external_transaction_identities` / `pluggy_transaction_id` único independente do vínculo ativo) e (b) detecção heurística na Caixa de Entrada comparando `(account_id, posted_at, amount_cents)` contra `account_movements` e `reconciled_transactions` legados (OFX/manual), alertando o usuário antes da conciliação.
6. **Qual será o esforço para remover o OFX?**  
   Estimativa provável de **9 horas** (entre 7h otimista e 12h pessimista, sem contingência). Veja detalhes em [effort-estimation.md](../../specs/meu-pluggy/effort-estimation.md).
7. **Qual será o esforço para implementar o Meu Pluggy?**  
   Estimativa provável de **35 horas** (entre 27h otimista e 46h pessimista, sem contingência), incluindo transferências PF/PJ no MVP, segurança de credenciais, deduplicação persistente e UI Web/Mobile.
8. **Qual será o esforço total revisado?**  
   Estimativa provável combinada de **44 horas** (ou **57,2 horas** com reserva de contingência de 30%).
9. **Precisaremos modificar o BigDev.Z Central?**  
   Não. Fora do escopo.
10. **Qual será o primeiro checkpoint de implementação recomendado?**  
    Após aprovação deste `CP-00.1` e revisão `CP-00.2`, iniciar pelo **`CP-01.0` (Inventário final e baseline de regressão)** seguido do **`CP-01.1` (Extração do motor de conciliação financeira)** antes de qualquer remoção do OFX.

---

## 4. Documentação Complementar Criada neste Checkpoint

- Especificação principal e critérios de aceite: [meu-pluggy.md](../../specs/meu-pluggy/meu-pluggy.md)
- Registro de decisões: [decisions.md](../../specs/meu-pluggy/decisions.md)
- Plano de descontinuação OFX e inventário: [ofx-decommissioning.md](../../specs/meu-pluggy/ofx-decommissioning.md)
- Arquitetura AS-IS / Transição / TO-BE: [architecture.md](../../specs/meu-pluggy/architecture.md)
- Segurança e isolamento multi-tenant: [security.md](../../specs/meu-pluggy/security.md)
- Modelo de dados e preservação histórica: [data-model.md](../../specs/meu-pluggy/data-model.md)
- Motor de conciliação e transferências PF/PJ: [financial-reconciliation.md](../../specs/meu-pluggy/financial-reconciliation.md)
- Estratégia de testes e invariantes: [testing-strategy.md](../../specs/meu-pluggy/testing-strategy.md)
- Estimativa de esforço detalhada: [effort-estimation.md](../../specs/meu-pluggy/effort-estimation.md)
- Roadmap incremental por checkpoints: [implementation-roadmap.md](../../specs/meu-pluggy/implementation-roadmap.md)
- Registro de riscos e mitigações: [risk-register.md](../../specs/meu-pluggy/risk-register.md)
