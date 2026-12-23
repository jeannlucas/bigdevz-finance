# Estratégia de Testes e Invariantes Financeiras

---

## 1. Invariantes Financeiras Obrigatórias (Pré e Pós-Remoção OFX)
1. **Zero Float:** Todo cálculo monetário permanece em inteiros `int64` (centavos) com validação `Money::MAX_CENTS`.
2. **Neutralidade de Importação:** Importar saldos ou transações da Pluggy para a Caixa de Entrada **jamais** altera `Account.balanceCents()` até haver conciliação confirmada.
3. **Preservação Histórica:** A soma de `account_movements` e os registros em `reconciled_transactions` pré-existentes permanecem idênticos antes e depois da Fase 01 (remoção OFX).
4. **Unicidade Contábil:** Uma mesma transação externa (`pluggy_transaction_id`) nunca gera dois `AccountMovement`, mesmo sob concorrência ou após exclusão e recriação de credenciais.

## 2. Cobertura por Frente (Mocks via `Http::fake()` — Sem Contas Reais)
- **Descontinuação OFX:** Verificar que `/api/spaces/{space}/ofx/parse` e `/reconcile` retornam `404`, ausência de `OfxScreen`/`OfxRepository`, e 100% de aprovação dos testes migrados (IDOR, período fechado, `lockForUpdate`, sugestão de match).
- **Núcleo Financeiro:** Regressão completa via `make check` (`php tests/domain.php`, `php artisan test` em PostgreSQL real, `flutter test`, `flutter analyze`, `pint --test`, `dart format`).
- **Meu Pluggy:**
  - Criptografia de `client_id`/`client_secret` e cache de `apiKey` criptografado;
  - Bloqueio IDOR/BOLA entre usuários diferentes e dentro do mesmo espaço `PJ`;
  - Revogação automática de vínculo quando membro é rebaixado ou removido do espaço;
  - Paginação completa (`next` cursor), janela incremental (`-3 dias`), `429 Retry-After` e falhas parciais sem avançar cursor;
  - `LOGIN_ERROR` / `USER_AUTHORIZATION_EXPIRED` e `consentExpiresAt` expirado;
  - Conciliação de `Payable`, `Installment`, `AccountMovement` existente, `TransferFunds` PF/PJ (ambos os lados) e `Idempotency-Key`;
  - Exclusão segura de credenciais preservando `external_transaction_identities` e `reconciled_transactions`.
