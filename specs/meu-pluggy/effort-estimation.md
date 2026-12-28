# Estimativa Revisada de Esforço — OFX Decommissioning + Meu Pluggy BYOC

---

## 1. A remoção do OFX aumenta ou reduz o esforço total?
**Aumenta o esforço total no curto prazo (+9h prováveis)** devido à necessidade de extrair o motor de conciliação sem quebrar regras financeiras, remover código de backend/frontend com segurança e migrar testes de regressão. Entretanto, **reduz significativamente a dívida técnica e o custo de manutenção** a médio prazo, evitando manter duas interfaces e dois fluxos concorrentes de conciliação.

---

## 2. Estimativa Consolidada (Desenvolvimento Assistido por IA)

| Bloco | Otimista | Provável | Pessimista | Horas Humanas (Dir. + Rev. + Homolog.) | Horas IA (Execução) | Contingência (30% sobre Provável) | Total c/ Contingência |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **Bloco A — Descontinuação OFX** | 7,0h | **9,0h** | 12,0h | 3,0h | 6,0h | +2,7h | **11,7h** |
| **Bloco B — Integração Meu Pluggy BYOC** | 27,0h | **35,0h** | 46,0h | 11,0h | 24,0h | +10,5h | **45,5h** |
| **Total Geral (A + B)** | **34,0h** | **44,0h** | **58,0h** | **14,0h** | **30,0h** | **+13,2h** | **57,2h** |

### Detalhamento por Sub-blocos (Provável)
- **Bloco A (9,0h):** Inventário & baseline (1,0h) + Extração do motor `ReconciliationMatcherService` (3,0h) + Remoção backend & migração de testes (2,0h) + Remoção frontend & limpeza (1,5h) + Regressão & auditoria histórica (1,5h).
- **Bloco B (35,0h):** Fundação & segurança de credenciais/tokens (5,0h) + Item IDs & vinculação de contas (4,0h) + Importação de saldos, transações & paginação (5,0h) + Caixa de Entrada, conciliação & deduplicação persistente (5,0h) + Transferências PF/PJ no MVP (4,0h) + Scheduler & histórico de sync (3,0h) + UI Flutter Web & Mobile (6,0h) + Segurança, regressão e homologação final (3,0h).


---
## Adendo CP-00.3 — Estimativa Recalculada (Otimista / Provável / Pessimista + 30% Contingência)
- **Planejamento, remediação (`CP-00.3`) e reauditoria (`CP-00.4`):** 6h prováveis (2h humano / 4h IA).
- **Baseline financeiro (`CP-01.0`) e descontinuação OFX (`CP-01.1`..`01.6`):** 14h prováveis (4h humano / 10h IA).
- **Fundação segura, identidade persistente, deduplicação, multi-tenant, transferências e sync (`CP-02`):** 38h prováveis (10h humano / 28h IA).
- **UX/UI, testes completos, homologação e rollback:** 14h prováveis (6h humano / 8h IA).
- **Totais sem contingência:** Otimista `56h` | **Provável `72h`** (`22h` humano + `50h` IA) | Pessimista `98h`.
- **Totais com 30% de contingência:** Otimista `72,8h` | **Provável `93,6h`** | Pessimista `127,4h`.
