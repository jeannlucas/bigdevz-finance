# Modelo de Dados & Preservação Histórica — Meu Pluggy BYOC

---

## 1. Avaliação de Alternativas para `reconciled_transactions`

Atualmente `reconciled_transactions` possui `(space_id, account_id, fitid)` como chave única e registra conciliações passadas (incluindo OFX).

| Critério | Alternativa A (Manter `reconciled_transactions` legada + nova tabela Pluggy) | Alternativa B (Evoluir `reconciled_transactions` in-place) | Alternativa C (Extrair identidade externa genérica + evoluir `reconciled_transactions`) |
| :--- | :---: | :---: | :---: |
| **Complexidade** | Baixa | Média | Média-Alta |
| **Integridade Financeira** | Alta, porém divide rastreabilidade em 2 tabelas | Alta, centraliza conciliação em 1 tabela | Muito Alta (separa *identidade externa* de *vínculo ativo*) |
| **Rastreabilidade** | Fragmentada | Unificada | Unificada e resiliente a reconexão |
| **Compatibilidade com Dados Existentes** | 100% | 100% (via migration aditiva) | 100% (via migration aditiva sem alterar histórico) |
| **Estratégia de Rollback** | Trivial | Simples (`DROP COLUMN`) | Simples |

### Decisão Recomendada: **Alternativa C (Híbrida: Evolução aditiva de `reconciled_transactions` + Tabela `external_transaction_identities`)**
- **Por quê?** A exclusão de credenciais Pluggy (`pluggy_connections`) ou troca de `Item ID` **não pode** apagar a prova de que uma transação externa já foi conciliada (`AC-PLG-016`).
- Se a deduplicação dependesse apenas de `pluggy_imported_transactions.pluggy_account_link_id` com `ON DELETE CASCADE`, excluir e recriar a conexão permitiria reimportar e duplicar transações já liquidadas!
- Portanto:
  1. `reconciled_transactions` permanece intacta com todos os registros OFX históricos (`source = 'ofx'` por default na nova coluna `source`), evoluindo aditivamente com `source` (`'ofx' | 'pluggy'`) e `external_identity_id` (nullable FK).
  2. Criamos `external_transaction_identities` vinculada apenas a `(space_id, account_id, provider, external_tx_id)` — **sem cascade delete a partir de `pluggy_connections` ou `pluggy_account_links`** — garantindo deduplicação eterna mesmo após desativação, exclusão de credenciais ou reconexão de Item ID.

---

## 2. Tabelas Propostas (6 Novas Tabelas + 1 Evolução Aditiva)

### 2.1. `pluggy_connections`
- **Responsabilidade:** Credenciais BYOC por usuário.
- **Colunas:** `id`, `user_id` (FK `users` cascade), `label` (`string(80)`), `client_id` (`text` encrypted), `client_secret` (`text` encrypted), `credentials_version` (`integer default 1`), `is_active` (`boolean default true`), `last_validated_at` (`timestamp nullable`), `last_error_code` (`string(64) nullable`), `disabled_at` (`timestamp nullable`), `timestamps`.
- **Índices:** `index(user_id)`.

### 2.2. `pluggy_items`
- **Responsabilidade:** Item IDs cadastrados pelo usuário.
- **Colunas:** `id`, `pluggy_connection_id` (FK cascade), `user_id` (FK cascade), `pluggy_item_id` (`string(64)`), `institution_name` (`string(120) nullable`), `status` (`string(40)`), `execution_status` (`string(40) nullable`), `consent_expires_at` (`timestamp nullable`), `next_auto_sync_at` (`timestamp nullable`), `last_synced_at` (`timestamp nullable`), `timestamps`.
- **Constraints:** `unique(['user_id', 'pluggy_item_id'])`.

### 2.3. `pluggy_account_links`
- **Responsabilidade:** Vínculo entre conta externa Pluggy e `Account` interna do `Space`, mais saldo de referência.
- **Colunas:** `id`, `pluggy_item_id` (FK cascade), `user_id` (FK cascade), `space_id` (FK `spaces` cascade), `account_id` (FK `accounts` cascade), `pluggy_account_id` (`string(64)`), `pluggy_account_name` (`string(120)`), `pluggy_account_type` (`string(30)`), `external_balance_cents` (`bigint nullable`), `external_balance_at` (`timestamp nullable`), `import_from_date` (`date nullable`), `last_imported_tx_date` (`date nullable`), `is_active` (`boolean default true`), `timestamps`.
- **Constraints:** `unique(['pluggy_item_id', 'pluggy_account_id'])`, `unique(['account_id'])` (uma `Account` interna só se vincula a uma conta Pluggy ativa por vez; ao desvincular/excluir conexão, o link pode ser removido sem afetar `external_transaction_identities`).

### 2.4. `external_transaction_identities` *(Nova tabela crítica para deduplicação persistente)*
- **Responsabilidade:** Registro imutável de transações externas já conhecidas/conciliadas para impedir duplicidades em reconexões.
- **Colunas:** `id`, `space_id` (FK `spaces` restrict), `account_id` (FK `accounts` restrict), `provider` (`string(20)` default `'pluggy'`), `external_tx_id` (`string(120)`), `fingerprint_hash` (`string(64)` — hash de `posted_at|amount_cents|type|normalized_desc`), `status` (`'reconciled' | 'ignored'`), `reconciled_transaction_id` (FK nullable), `timestamps`.
- **Constraints:** `unique(['space_id', 'account_id', 'provider', 'external_tx_id'])`.
- **Retenção:** **Nunca sofre cascade delete** quando credenciais ou links Pluggy são excluídos.

### 2.5. `pluggy_imported_transactions` (Caixa de Entrada)
- **Responsabilidade:** Fila de transações importadas aguardando decisão humana.
- **Colunas:** `id`, `space_id` (FK), `account_id` (FK), `pluggy_account_link_id` (FK nullable, `nullOnDelete`), `external_identity_id` (FK nullable), `pluggy_transaction_id` (`string(120)`), `amount_cents` (`bigint`), `type` (`'credit' | 'debit'`), `posted_at` (`date`), `description` (`string(255)`), `pluggy_status` (`'POSTED' | 'PENDING'`), `inbox_status` (`'pending' | 'reconciled' | 'ignored'`), `reconciled_transaction_id` (FK nullable), `possible_duplicate_of_movement_id` (`bigint nullable`), `timestamps`.
- **Constraints:** `unique(['space_id', 'account_id', 'pluggy_transaction_id'])`, `index(['space_id', 'inbox_status', 'posted_at'])`.

### 2.6. `pluggy_sync_logs`
- **Responsabilidade:** Auditoria operacional das sincronizações.
- **Colunas:** `id`, `pluggy_connection_id` (FK `nullOnDelete`), `user_id` (FK), `pluggy_item_id` (FK `nullOnDelete`), `trigger` (`'manual' | 'scheduled'`), `status` (`'running' | 'success' | 'partial' | 'failed'`), `accounts_updated` (`integer`), `transactions_imported` (`integer`), `error_code` (`string(64) nullable`), `error_message` (`string(255) nullable`), `started_at`, `finished_at`.

### 2.7. Evolução Aditiva em `reconciled_transactions`
- Nova migration adicionando:
  - `source` (`string(20) default 'ofx'` para preservar 100% dos registros legados);
  - `external_identity_id` (`foreignId nullable` para `external_transaction_identities`);
  - `transfer_id` (`foreignId nullable` para suportar conciliação de transferências PF/PJ).
- **Rollback:** Todas as novas tabelas são isoladas e podem ser revertidas com `DROP TABLE` sem tocar em dados financeiros pré-existentes.


---
## Adendo CP-00.3 — Remediação do Modelo de Dados
Ver especificação consolidada em `remediation/CP-00.3-DATA-MODEL-CHANGES.md`:
- FKs compostas `(id, space_id)` em todas as tabelas Pluggy (`AUD-PLG-004`).
- `ON DELETE RESTRICT` para histórico financeiro; exclusão de credenciais limpa apenas segredos.
- `reconciled_transactions`: migration aditiva tornando `fitid` nullable e preservando histórico OFX.
- `transfer_reconciliation_links` com `UNIQUE(transfer_id, leg_role)` e `UNIQUE(imported_transaction_id)` (`AUD-PLG-005`).
- `raw_amount_text` + `bcmath` + baixa restrita a `POSTED` (`AUD-PLG-012`).
