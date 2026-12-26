# Roadmap Incremental por Checkpoints — OFX → Meu Pluggy BYOC

> **Janela de Transição:** Recomenda-se executar a Fase 01 e Fase 02 em branch dedicada (`feature/meu-pluggy-byoc`) a partir da `dev`, mantendo a `main` estável com o fluxo atual até a conclusão do `CP-02.9` e `CP-03.0`. Assim, não há remoção prematura em produção antes do substituto estar 100% homologado.

| Checkpoint | Objetivo | Dependências | Entregáveis Principais | Est. Provável | Critério de Aceite / Gate |
| :--- | :--- | :---: | :--- | :---: | :--- |
| **CP-00.1** | Revisão da auditoria e especificação formal *(Atual)* | — | 12 documentos em `docs/reports/` e `specs/meu-pluggy/` | Concluído | Aprovação humana explícita |
| **CP-00.2** | Revisão independente de arquitetura, segurança e plano OFX | `CP-00.1` | Parecer final e aprovação para iniciar Fase 01 | 1h | Aprovação humana |
| **CP-01.0** | Inventário final e baseline de regressão | `CP-00.2` | `make check` 100% verde gravado como baseline | 1h | Zero falhas no baseline |
| **CP-01.1** | Extração do motor de conciliação independente | `CP-01.0` | `ReconciliationMatcherService` + `ReconcileImportedTransaction` | 3h | Testes financeiros migrados verdes |
| **CP-01.2** | Remoção do backend exclusivo de OFX | `CP-01.1` | Remoção de `OfxParserService`, `OfxReconciliationController` e rotas `/ofx/*` | 2h | `php artisan test` verde; `/ofx/*` retorna 404 |
| **CP-01.3** | Remoção do frontend exclusivo de OFX | `CP-01.2` | Remoção de `ofx_screen.dart`, `ofx_repository.dart`, link em `settings_screen.dart` | 1,5h | `flutter test` e `flutter analyze` verdes |
| **CP-01.4** | Limpeza de referências obsoletas | `CP-01.3` | Remoção de strings/testes exclusivos de parsing OFX | 0,5h | Zero referências órfãs |
| **CP-01.5** | Validação histórica e regressão financeira | `CP-01.4` | Verificação de integridade em `reconciled_transactions` e saldos | 0,5h | `AC-DECOM-001..006` atendidos |
| **CP-01.6** | Auditoria de encerramento da descontinuação OFX | `CP-01.5` | `make check` verde + revisão humana | 0,5h | Gate humano para Fase 02 |
| **CP-02.0** | PoC isolada do `PluggyHttpClient` com mocks | `CP-01.6` | Cliente HTTP + testes `Http::fake()` | 2h | Auth, rate limit e paginação validados |
| **CP-02.1** | Fundação segura e credenciais individuais | `CP-02.0` | `pluggy_connections`, criptografia, cache isolado, endpoints CRUD | 3h | `AC-PLG-003..006` verdes |
| **CP-02.2** | Item IDs e vinculação de contas | `CP-02.1` | `pluggy_items`, `pluggy_account_links`, validação de permissões Space | 4h | `AC-PLG-007..010` verdes |
| **CP-02.3** | Importação de saldos e transações | `CP-02.2` | `pluggy_imported_transactions`, carga inicial/incremental, `external_balance_cents` | 5h | `AC-PLG-011..012` verdes |
| **CP-02.4** | Caixa de entrada financeira (API) | `CP-02.3` | Listagem filtrável de pendências e contadores | 2h | `AC-PLG-013` verde |
| **CP-02.5** | Conciliação e deduplicação persistente | `CP-02.4` | `external_transaction_identities`, evolução `reconciled_transactions`, ações de baixa | 3h | `AC-PLG-014, 016, 017` verdes |
| **CP-02.6** | Transferências PF/PJ no MVP | `CP-02.5` | `new_transfer` e `match_transfer` intra/cross-space via `TransferFunds` | 4h | `AC-PLG-015` verde |
| **CP-02.7** | Scheduler e histórico de sincronizações | `CP-02.3` | Comando `pluggy:sync`, `Cache::lock`, `pluggy_sync_logs`, tratamento `429` | 3h | `AC-PLG-018..020` verdes |
| **CP-02.8** | Interface Flutter Web e Mobile | `CP-02.6, 02.7` | Telas Configurações → Meu Pluggy, Caixa de Entrada, Conta c/ Saldo Banco | 6h | Responsividade Web/Mobile + widget tests |
| **CP-02.9** | Segurança, regressão e homologação | `CP-02.8` | Auditoria IDOR/BOLA, Chrome DevTools MCP, `make check` | 3h | `make check` 100% verde |
| **CP-03.0** | Auditoria final de prontidão | `CP-02.9` | Checklist de produção e revisão de diff | 1h | Aprovação humana |
| **CP-03.1** | Planejamento de ativação controlada | `CP-03.0` | Merge `dev` → PR `main` → Tag SemVer | 0,5h | Autorização explícita de Jeann Lucas |

*Observação:* Cada checkpoint possui rollback isolado por commit/migration reversível (`DROP TABLE` das tabelas aditivas sem afetar tabelas do núcleo financeiro).


---
## Adendo CP-00.3 — Roadmap Revisado
- **Fase 00 (Planejamento):** `CP-00.0` → `CP-00.1` → `CP-00.2` (RED) → `CP-00.3` (Remediação) → `CP-00.4` (Reauditoria).
- **Fase 01 (Descontinuação OFX):** `CP-01.0` (Baseline financeiro com manifesto/hashes) → `CP-01.1` (Caracterização + extração do motor) → `CP-01.2`/`01.3` (Corte coordenado Backend/Web/Mobile) → `CP-01.4`..`01.6` (Limpeza, regressão e auditoria).
- **Fase 02 (Meu Pluggy BYOC):** Segurança, identidade persistente e integridade referencial **antes** da importação; conciliação de transferências **antes** da homologação do MVP.
- **Fase 03 (Encerramento):** Auditoria final, homologação e ativação controlada (apenas após decisão contratual `DEC-PLG-017`).

## Adendo de 2026-12-02 — Alternativa C aprovada

A decisão [DEC-PLG-022](decisions.md) substitui a posição da POC na tabela histórica. A sequência vigente é CP-01.1 → CP-01.1.1 → CP-01.1.2 → POC isolada com mocks → avaliação de viabilidade → eventual autorização do corte OFX. CP-01.1.2 e POC exigem autorização específica do proprietário. O gate operacional OFX e os gates de homologação individual e contratual permanecem bloqueados.
