# Motor de Conciliação Financeira, Transferências PF/PJ e Sincronização

---

## 1. Extração do Motor de Conciliação Independente

A partir de `OfxReconciliationController.php`, extraem-se dois componentes agnósticos a fornecedor no namespace `App\Services\Reconciliation` / `App\Actions\Reconciliation`:

1. **`ReconciliationMatcherService`:**
   - Recebe transações normalizadas (`ExternalTransactionData`: `externalId`, `type`, `amountCents`, `postedAt`, `description`) e a `Account`.
   - Busca `Payable` em aberto (`paid_cents < amount_cents`, `cancelled_at IS NULL`) com mesmo `remainingCents()` e `due_date` dentro de `+/- 7 dias`.
   - Busca `Installment` em aberto (`received_cents < amount_cents`) com mesmo `remainingCents()` e `due_date` dentro de `+/- 7 dias`.
   - Verifica **possível duplicidade histórica (OFX ou manual)** consultando `AccountMovement` / `ReconciledTransaction` na mesma conta com mesmo `amount_cents` e `effective_date` (`+/- 1 dia`), retornando flag de alerta sem bloquear a decisão humana.
   - Verifica **sugestão de transferência** quando houver `Transfer` existente ou transação oposta pendente em outra conta do usuário (inclusive outro `Space` PF/PJ) com mesmo valor em `+/- 1 dia`.

2. **`ReconcileImportedTransaction` (Action):**
   - Executa estritamente dentro de `DB::transaction` com `lockForUpdate()`.
   - Valida `Space::ensureCan($user, ...)` e `Space::ensureDateNotClosed($postedAt)`.
   - Exige `Idempotency-Key` no endpoint HTTP.
   - Suporta 6 ações canônicas:
     1. `match_payable` → invoca `PayPayable` (suporta pagamento total ou parcial conforme saldo remanescente).
     2. `match_installment` → invoca `ReceiveInstallment` (suporta recebimento total ou parcial).
     3. `match_movement` → vincula à `AccountMovement` manual já existente sem criar novo movimento contábil (evita duplicação).
     4. `new_movement` → cria `Payable` + `PayPayable` (débito) ou `Agreement`/`Installment` + `ReceiveInstallment` (crédito).
     5. `match_transfer` / `new_transfer` → vincula a `Transfer` existente ou cria nova via `TransferFunds` (intra-space ou cross-space PF/PJ).
     6. `ignore` → marca como ignorada na Caixa de Entrada e grava em `external_transaction_identities` para não reaparecer.

---

## 2. Transferências PF/PJ no MVP (`DEC-PLG-015`)

- **Cenário 1 — Apenas uma conta conectada:** O usuário seleciona `new_transfer`, escolhe a conta destino/origem interna (no mesmo espaço ou em outro espaço PF/PJ ao qual tenha acesso) e o sistema executa `TransferFunds`, criando os dois `AccountMovement` (débito e crédito) sem gerar receita/despesa.
- **Cenário 2 — Ambas as contas conectadas (ex: PJ e PF na Pluggy):**
  - Ao conciliar o lado A (débito na PJ) criando uma `Transfer` via `TransferFunds`, o `transfer_id` é gravado.
  - Ao abrir o lado B (crédito na PF) na Caixa de Entrada, o matcher sugere `match_transfer` apontando para a `Transfer` recém-criada (`transfer_id`), permitindo associar ambos os lados importados à mesma transferência sem duplicar movimento!
- **Tarifas e divergências:** Se houver tarifa bancária (ex: TED/DOC), o valor da transferência é conciliado pelo valor líquido/principal e a tarifa é tratada como lançamento separado ou ajuste explícito; divergências de data (`D+0` vs `D+1`) são toleradas na janela de `+/- 2 dias`.
- **Permissões cross-space:** Validadas exatamente como em `TransferController::store` (`$request->user()->spaces()->findOrFail($destinationSpaceId)` + `ensureCan(..., 'transfer_funds')`).

---

## 3. Importação de Saldos e Sincronização Resiliente

- **Saldos (`DEC-PLG-014`):** `external_balance_cents` é atualizado apenas em `pluggy_account_links` como referência visual. Nunca altera `opening_balance_cents` nem gera `AccountMovement`.
- **Paginação e Janela Incremental:**
  - Carga inicial usa `from = import_from_date` escolhido pelo usuário.
  - Carga incremental usa `from = last_imported_tx_date - 3 dias` (janela de sobreposição para capturar compensações ou mudanças de `PENDING` → `POSTED`).
  - Percorre todas as páginas via cursor `next` antes de avançar `last_imported_tx_date`.
- **Transações `PENDING`:** Transações com status `PENDING` na Pluggy podem ser exibidas com badge *"Pendente no banco"* ou aguardarem `POSTED` antes de permitir liquidação contábil (regra segura padrão: permitir conciliação apenas de `POSTED`, ou exibir aviso explícito).
- **Concorrência e Rate Limits:**
  - `Cache::lock("pluggy:sync:conn:{$connectionId}", 300)` evita execução simultânea entre o `scheduler` e o botão "Importar agora".
  - Resposta HTTP `429` respeita header `Retry-After` e encerra o lote graciosamente com status `partial` em `pluggy_sync_logs`.
