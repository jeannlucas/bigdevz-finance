# Especificação: Descontinuação do Módulo OFX

> **Decisões relacionadas:** `DEC-PLG-010`, `DEC-PLG-011`, `DEC-PLG-012`, `DEC-PLG-013`  
> **Escopo:** Inventário completo, estratégia incremental de remoção e critérios de aceite.

---

## 1. Inventário Completo do Módulo OFX (Evidências do Código-Fonte)

### 1.1. Backend Laravel (`apps/api`)
| Arquivo ou Componente | Responsabilidade | Dependências | Classificação | Ação Proposta | Risco |
| :--- | :--- | :--- | :---: | :--- | :---: |
| `app/Services/OfxParserService.php` | Parser SGML/XML de arquivos OFX e conversão ISO-8859-1/UTF-8 | `Money` | **REMOVE** | Remover no `CP-01.2` após extração | Baixo |
| `app/Http/Controllers/Api/OfxReconciliationController.php` | Endpoints `/ofx/parse` e `/ofx/reconcile`, sugestão de match e liquidação atômica | `OfxParserService`, `PayPayable`, `ReceiveInstallment`, `ReconciledTransaction`, `Space` | **EXTRACT** + **REMOVE** | Extrair motor de sugestão e conciliação no `CP-01.1`; remover controller no `CP-01.2` | Médio |
| `routes/api.php` (L13, L89, L90) | Registro de `POST /spaces/{space}/ofx/parse` e `/ofx/reconcile` | `OfxReconciliationController` | **REMOVE** | Remover rotas exclusivas OFX no `CP-01.2` | Baixo |
| `app/Models/ReconciledTransaction.php` | Model de transações conciliadas (`fitid`, `matched_type`, `account_movement_id`) | `Space`, `Account`, `AccountMovement` | **REFACTOR** | Preservar dados históricos e evoluir para rastreabilidade genérica | Médio |
| `database/migrations/2026_11_09_140000_create_reconciled_transactions_table.php` | Migration histórica da tabela `reconciled_transactions` | `spaces`, `accounts`, `account_movements` | **LEGACY** | **Manter intacta** (nunca editar migration aplicada) | Nulo |
| `tests/Feature/OfxReconciliationTest.php` | Testes de sugestão, baixa, criação de movimento e deduplicação | `OfxReconciliationController`, `ReconciledTransaction` | **EXTRACT** + **REMOVE** | Migrar asserções financeiras para testes do novo motor (`CP-01.1`); remover testes de parsing OFX (`CP-01.2`) | Médio |
| `tests/Feature/OfxHardeningSecurityTest.php` | Testes de encoding OFX, IDOR, período fechado e `lockForUpdate` | `OfxReconciliationController` | **EXTRACT** + **REMOVE** | Migrar testes de segurança/IDOR/concorrência; remover testes de parsing SGML/XML | Médio |
| `composer.json` | Dependências PHP | Nenhuma lib OFX instalada (`OfxParserService` é PHP puro) | **KEEP** | Nenhuma dependência Composer a remover | Nulo |

### 1.2. Frontend Flutter Web e Mobile (`apps/mobile`)
| Arquivo ou Componente | Responsabilidade | Dependências | Classificação | Ação Proposta | Risco |
| :--- | :--- | :--- | :---: | :--- | :---: |
| `lib/features/reconciliation/ofx_screen.dart` | Tela de upload/colagem OFX e revisão assistida de conciliação | `OfxRepository`, `OfxModels`, `Account`, `Category` | **EXTRACT** + **REMOVE** | Reaproveitar padrões visuais na nova tela de Conciliação Bancária (`CP-02.8`); remover tela OFX (`CP-01.3`) | Médio |
| `lib/features/reconciliation/ofx_repository.dart` | Chamadas HTTP `/ofx/parse` e `/ofx/reconcile` | `ApiClient`, `ofx_models.dart` | **REMOVE** | Remover no `CP-01.3` (substituído por `ReconciliationRepository`) | Baixo |
| `lib/features/reconciliation/ofx_models.dart` | DTOs `OfxSuggestedMatch`, `OfxTransactionItem`, `OfxParseResult` | `Money` | **REFACTOR** | Evoluir/substituir por modelos genéricos de conciliação | Baixo |
| `lib/features/settings/settings_screen.dart` (L14, L132-135) | Link "Conciliação Bancária OFX" nas configurações do espaço | `OfxScreen` | **REFACTOR** | Remover atalho OFX (`CP-01.3`) e adicionar entrada para Meu Pluggy e Conciliação Bancária | Baixo |
| `test/features/ofx_repository_test.dart` | Testes unitários de chamadas `/ofx/*` | `OfxRepository` | **REMOVE** | Remover no `CP-01.3` | Nulo |
| `test/features/ofx_screen_test.dart` | Testes de widget da tela OFX (sugestão, badge duplicado) | `OfxScreen` | **EXTRACT** + **REMOVE** | Migrar testes de UI de conciliação para a nova tela; remover testes de input OFX | Baixo |
| `pubspec.yaml` | Dependências Dart | Nenhuma lib OFX instalada | **KEEP** | Nenhuma dependência Dart a remover | Nulo |

### 1.3. Infraestrutura, Scripts e Documentação
| Arquivo ou Componente | Responsabilidade | Classificação | Ação Proposta | Risco |
| :--- | :--- | :---: | :--- | :---: |
| `Makefile`, `scripts/check.sh`, `.github/workflows/*` | Quality Gate oficial (`make check`) | **KEEP** | Nenhuma referência exclusiva a OFX; manter intacto | Nulo |
| `specs/financeiro/financeiro.md` (`AC-FIN-023`) | Critério de aceite histórico do OFX | **LEGACY** | Marcar `AC-FIN-023` como descontinuado/substituído por `specs/meu-pluggy/` | Nulo |
| `docs/reports/bigdevz-finance-analysis.md`, `docs/pilot/*`, `docs/operations/pilot-runbook.md` | Documentação operacional de piloto com OFX | **LEGACY** | Preservar registro histórico com nota de descontinuação | Nulo |

---

## 2. Estratégia Incremental e Reversível de Remoção
1. **Janela de transição:** Como o BigDev.Z Finance é privado e restrito a convidados, a remoção ocorrerá em fase dedicada (`Fase 01`) **antes** da ativação do Meu Pluggy, ou protegida por feature flag caso haja necessidade de convivência temporária em produção.
2. **Ordem obrigatória:**
   - Primeiro (`CP-01.1`): Extrair `ReconciliationMatcherService` e `ReconcileImportedTransactionAction` mantendo os endpoints OFX temporariamente delegando ao novo motor, garantindo que 100% dos testes financeiros passem.
   - Segundo (`CP-01.2`): Remover rotas `/ofx/parse`, `/ofx/reconcile`, `OfxReconciliationController` e `OfxParserService`.
   - Terceiro (`CP-01.3` / `CP-01.4`): Remover `ofx_screen.dart`, `ofx_repository.dart`, link em `settings_screen.dart` e referências órfãs.
   - Quarto (`CP-01.5`): Executar `make check` completo e validar preservação integral de saldos e registros históricos.

## 3. Critérios de Aceite da Remoção do OFX (`AC-DECOM-001..006`)
- **AC-DECOM-001:** Nenhuma rota `/ofx/*` ativa em `routes/api.php`.
- **AC-DECOM-002:** Nenhum arquivo de parser/upload OFX (`OfxParserService`, `OfxReconciliationController`, `ofx_screen.dart`, `ofx_repository.dart`) ativo no código.
- **AC-DECOM-003:** Zero referências órfãs em código-fonte ou testes quebrados.
- **AC-DECOM-004:** 100% dos registros pré-existentes em `reconciled_transactions` e `account_movements` preservados sem alteração de valores ou datas.
- **AC-DECOM-005:** Lançamentos manuais, Pagar, Receber, Transferências PF/PJ, Ajustes de Abertura e Relatórios funcionando integralmente.
- **AC-DECOM-006:** `make check` (`scripts/check.sh --full`) aprovado com 0 erros.

## 4. Condição vigente para iniciar o corte OFX (2026-12-02)

A [DEC-PLG-022](decisions.md) acrescenta à sequência histórica a conclusão aprovada do CP-01.1.2 e uma POC isolada com mocks, ambos sujeitos a autorização própria, antes da avaliação de viabilidade e da eventual autorização do corte OFX. Aplicam-se também os requisitos da DEC-PLG-020 de ausência comprovada de dependências externas e de compatibilidade Web/Mobile. O gate operacional OFX está bloqueado.
