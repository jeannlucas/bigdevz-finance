# Arquitetura — Meu Pluggy BYOC & Descontinuação OFX

---

## 1. Arquitetura AS-IS (Atual)

```mermaid
flowchart LR
    U["Flutter Web / Mobile"] -->|"Upload/Cola OFX"| OFX["OfxReconciliationController\n+ OfxParserService"]
    U -->|"Lançamentos Manuais"| MAN["Payable / Agreement / Transfer Controllers"]
    OFX -->|"Grava fitid"| RT[("reconciled_transactions")]
    OFX -->|"Liquida / Cria"| CORE["Núcleo Financeiro\n(PayPayable, ReceiveInstallment, TransferFunds)"]
    MAN --> CORE
    CORE --> AM[("account_movements")]
    AM --> PG[("PostgreSQL 17")]
```

## 2. Arquitetura de Transição (Fase 01 — Extração e Descontinuação OFX)

```mermaid
flowchart LR
    U["Flutter Web / Mobile"] -->|"Endpoints legados (temporários)"| OFX["OfxReconciliationController\n(somente adapter HTTP)"]
    OFX -->|"Delega sugestão e baixa"| ENGINE["Motor de Conciliação Independente\n(ReconciliationMatcherService + ReconcileImportedTransaction)"]
    ENGINE --> RT[("reconciled_transactions")]
    ENGINE --> CORE["Núcleo Financeiro Preservado"]
```
> *No `CP-01.2` e `CP-01.3`, `OfxParserService`, `OfxReconciliationController` e `ofx_screen.dart` são removidos, mantendo o `ENGINE` intacto para receber o Meu Pluggy.*

## 3. Arquitetura TO-BE (Final — Sem OFX, com Meu Pluggy BYOC)

```mermaid
flowchart TB
    subgraph Ext["Externo (Pluggy & Bancos)"]
        BANK["Instituições Financeiras\n(Open Finance)"] -->|"Auto-Sync ~24h"| PLUGGY["Pluggy API\n(api.pluggy.ai)"]
    end

    subgraph Client["Flutter Web (Desktop) & Mobile"]
        SET["Configurações → Meu Pluggy\n(Guia, Credenciais, Items, Vínculos)"]
        INBOX["Conciliação Bancária\n(Caixa de Entrada + Transferências)"]
        ACC["Contas Financeiras\n(Saldo Finance vs. Saldo Banco)"]
    end

    subgraph API["Laravel 13 API & Scheduler"]
        CTRL["PluggyIntegrationController\n& ReconciliationController"]
        HTTP["PluggyHttpClient\n(Auth, Retry-After, Timeout)"]
        SYNC["PluggySyncService\n+ Comando pluggy:sync"]
        ENGINE["Motor de Conciliação Independente"]
        CORE["Núcleo Financeiro\n(Money, PayPayable, ReceiveInstallment, TransferFunds)"]
    end

    subgraph Infra["PostgreSQL 17 & Cache"]
        DB_PLG[("pluggy_connections\npluggy_items\npluggy_account_links\npluggy_imported_transactions\npluggy_sync_logs")]
        DB_ID[("external_transaction_identities\nreconciled_transactions")]
        DB_FIN[("accounts, account_movements\npayables, installments, transfers")]
        CACHE[("cache (database)\napiKey isolada por user/conn")]
    end

    SET & INBOX & ACC -->|"Sanctum + Space Scope"| CTRL
    CTRL --> HTTP -->|"HTTPS X-API-KEY"| PLUGGY
    HTTP <--> CACHE
    SYNC -->|"Cache::lock + Throttle"| HTTP
    SYNC --> DB_PLG
    CTRL --> ENGINE --> DB_ID & CORE --> DB_FIN
```

---

## 4. Diagramas de Sequência e Fluxo

### 4.1. Sequência de Autenticação e Cache Isolado
```mermaid
sequenceDiagram
    actor U as Usuário
    participant API as Laravel API
    participant DB as PostgreSQL (encrypted)
    participant C as Cache (database)
    participant P as api.pluggy.ai

    U->>API: POST /api/integrations/pluggy/credentials (clientId, clientSecret)
    API->>P: POST /auth {clientId, clientSecret}
    alt Credenciais Inválidas (401/403)
        P-->>API: 401 Unauthorized
        API-->>U: 422 Credenciais inválidas no Meu Pluggy
    else Válidas (200)
        P-->>API: 200 {apiKey} (TTL 2h)
        API->>DB: Salva client_id + client_secret (cast encrypted) para user_id
        API->>C: Cache::put("pluggy:api_key:user:{uid}:conn:{cid}", Crypt::encryptString(apiKey), 110 min)
        API-->>U: 201 Conexão validada e salva
    end
```

### 4.2. Sequência de Sincronização (Importação Pluggy → Caixa de Entrada)
```mermaid
sequenceDiagram
    participant SCH as Scheduler (schedule:work) / Botão Importar
    participant LOCK as Cache::lock (conn_id)
    participant SYNC as PluggySyncService
    participant P as api.pluggy.ai
    participant DB as PostgreSQL

    SCH->>LOCK: Adquire lock (TTL 300s)
    alt Lock ocupado
        LOCK-->>SCH: Aborta execução duplicada
    else Lock adquirido
        SYNC->>P: GET /items/{itemId}
        alt status == LOGIN_ERROR / USER_AUTHORIZATION_EXPIRED
            SYNC->>DB: Atualiza pluggy_items.status + pluggy_sync_logs (erro consentimento)
        else Item válido
            SYNC->>P: GET /accounts?itemId={itemId}
            SYNC->>DB: Atualiza external_balance_cents (apenas referência!)
            loop Paginação cursor (next) até fim
                SYNC->>P: GET /transactions?accountId=...&from={checkpoint-3d}
                alt HTTP 429 Too Many Requests
                    SYNC->>SYNC: Aguarda Retry-After / aborta com status partial
                else HTTP 200
                    SYNC->>DB: Upsert em pluggy_imported_transactions (pending)
                end
            end
            SYNC->>DB: Atualiza last_imported_tx_date somente após persistência 100% OK
        end
        SYNC->>LOCK: Libera lock
    end
```

### 4.3. Isolamento Multi-Tenant (PF/PJ)
```mermaid
flowchart LR
    U1["Usuário A (Admin PJ + Dono PF)"] -->|"Dono exclusivo"| C1["PluggyConnection A"]
    U2["Usuário B (Financeiro PJ)"] -->|"Dono exclusivo"| C2["PluggyConnection B"]
    C1 -->|"Vínculo permitido (Admin/Financeiro)"| ACC_PJ["Conta Bancária PJ (Space PJ)"]
    C2 -.->|"Bloqueado: User B não vê credencial A"| C1
    U3["Usuário C (Operador/Contador PJ)"] -.->|"403 Forbidden para vincular/conciliar"| ACC_PJ
```

---

## 5. Wireframes Conceituais (UX/UI Web Desktop & Mobile)

### 5.1. Configurações → Integrações → Meu Pluggy (Desktop `maxWidth: 960` / Mobile empilhado)
```text
+-------------------------------------------------------------------+
| Integrações > Meu Pluggy                         [Ativo / Inativo]|
+-------------------------------------------------------------------+
| [Banner Informativo] Integração opcional (BYOC). Suas senhas      |
| bancárias ficam apenas na Pluggy. [Abrir Meu Pluggy ↗] [Guia ▾]   |
+-------------------------------------------------------------------+
| 1. Credenciais de API                                             |
|    Client ID: ••••••••-1a2b  | Client Secret: ••••••••••••        |
|    [Substituir Credenciais]   [Desativar]   [Excluir Integração]  |
+-------------------------------------------------------------------+
| 2. Conexões Bancárias (Item IDs)                 [+ Adicionar ID] |
|    • Itaú Unibanco   | Status: UPDATED | Expira: 12/10/2027       |
|      Contas: Conta Corrente -> [Vinculada: ITAU PJ]  [Importar]   |
|    • Nubank          | Status: LOGIN_ERROR (Reautorizar na Pluggy)|
+-------------------------------------------------------------------+
| 3. Histórico de Sincronizações (Últimas 10)                       |
|    01/12 06:00 | Agendada | 2 contas | 14 transações | Sucesso    |
+-------------------------------------------------------------------+
```

### 5.2. Conciliação Bancária (Substitui `OfxScreen`, reaproveitando cards e filtros)
```text
+-------------------------------------------------------------------+
| Conciliação Bancária         [Espaço: PJ ▾] [Conta: Todas ▾]      |
| [Status: Pendentes (12) ▾]   [Período: Últimos 30 dias ▾]         |
+-------------------------------------------------------------------+
| Saldo no Finance: R$ 15.200,00 | Saldo Banco (Pluggy): R$ 14.950  |
| Divergência: -R$ 250,00 (12 pendentes) | Atualizado há 2h         |
+-------------------------------------------------------------------+
| [DÉBITO] 01/12/2026 | -R$ 250,00 | ELEKTRO ENERGIA                |
| Sugestão (Alta): Pagar "Conta de Energia" (R$ 250,00 - Venc 02/12)|
| Ação: [Vincular Pagar] [Vinc. Transf.] [Novo Lanç.] [Ignorar]     |
+-------------------------------------------------------------------+
```


---
## Adendo CP-00.3 — Remediação Arquitetural
Ver especificação consolidada em `remediation/CP-00.3-ARCHITECTURE-CHANGES.md`:
- Contrato HTTP corrigido exclusivamente para `GET https://api.pluggy.ai/v2/transactions` (cursor `next`/`after`, máx 500, sem `page`/`pageSize`, sem combinar `dateFrom` com `createdAtFrom`).
- Sincronização com fencing (`authorization_version`, `credential_generation`, `connection_generation` + `SELECT ... FOR UPDATE` antes de persistir) e diferenciação Banco→Pluggy vs Pluggy→Finance.
- UX/UI distingue saldo interno, saldo bancário de referência + timestamp, última atualização Pluggy, última importação Finance, pendentes e possíveis duplicidades (`AUD-PLG-016`).
