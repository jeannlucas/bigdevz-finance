# Registro de Decisões — Integração Meu Pluggy BYOC & Descontinuação OFX

> **Contexto:** Decisões do proprietário consolidadas no `CP-00.1` (alinhadas aos ADRs em `docs/decisions/`).

| ID | Decisão | Status | Impacto |
| :--- | :--- | :---: | :--- |
| **DEC-PLG-001** | BigDev.Z Finance é aplicação privada, gratuita, multi-tenant e restrita a usuários convidados. | Aprovada | Define escopo fechado de usuários e uso não comercial. |
| **DEC-PLG-002** | Integração utilizará o modelo **BYOC (Bring Your Own Credentials)**. | Aprovada | Elimina credencial centralizada; cada usuário traz suas chaves. |
| **DEC-PLG-003** | Cada usuário possuirá sua própria conta no Meu Pluggy. | Aprovada | Onboarding bancário ocorre fora do BigDev.Z Finance. |
| **DEC-PLG-004** | Cada usuário utilizará suas próprias credenciais (`Client ID`, `Client Secret`) e `Item IDs`. | Aprovada | Titularidade estrita por `user_id` com criptografia individual. |
| **DEC-PLG-005** | Toda vinculação e autorização bancária ocorrerá diretamente na Pluggy. | Aprovada | Sem Pluggy Connect Widget nem captura de senhas bancárias. |
| **DEC-PLG-006** | Não haverá credenciais globais da Pluggy no sistema ou em `.env`. | Aprovada | Proibido `PLUGGY_CLIENT_ID`/`PLUGGY_CLIENT_SECRET` globais. |
| **DEC-PLG-007** | Não haverá contratação de API comercial neste momento. | Aprovada | Uso restrito aos recursos e limites do conector `MeuPluggy`. |
| **DEC-PLG-008** | A integração será opcional; o Finance permanece 100% funcional sem ela. | Aprovada | Lançamentos manuais preservados integralmente. |
| **DEC-PLG-009** | O BigDev.Z Central permanece fora do escopo. | Aprovada | Zero alterações no ecossistema Central. |
| **DEC-PLG-010** | O núcleo financeiro existente (`Money`, `Actions`, `AccountMovement`) deverá ser preservado. | Aprovada | Nenhuma refatoração nas regras contábeis centrais. |
| **DEC-PLG-011** | O módulo de importação OFX será completamente descontinuado e removido. | Aprovada | Remoção incremental após extração do motor de conciliação. |
| **DEC-PLG-012** | A lógica reutilizável de conciliação financeira será desacoplada do OFX. | Aprovada | Criação de camada independente de fornecedor/formato. |
| **DEC-PLG-013** | Os lançamentos financeiros históricos (inclusive importados via OFX) serão preservados. | Aprovada | Zero exclusão de `account_movements` ou `reconciled_transactions`. |
| **DEC-PLG-014** | Saldo bancário importado será apenas referência visual, sem sobrescrever saldo interno. | Aprovada | Respeita `ADR 0004` e `AC-FIN-008` (imutabilidade contábil). |
| **DEC-PLG-015** | Conciliação manual assistida de transferências PF/PJ fará parte do MVP. | Aprovada | Suporta transferência intra-space e cross-space via `TransferFunds`. |
| **DEC-PLG-016** | Nenhuma movimentação será contabilizada automaticamente sem regras explícitas. | Aprovada | Importação alimenta Caixa de Entrada; efeito contábil exige ação humana. |
| **DEC-PLG-017** | Compatibilidade contratual do modelo BYOC privado multiusuário permanece como pendência. | Pendente | Documentada no `risk-register.md` para validação futura. |
| **DEC-PLG-018** | Não entrar em contato com a Pluggy neste checkpoint. | Aprovada | Respeitado integralmente. |


---

## Decisões Formalmente Aprovadas pelo Proprietário (CP-00.4 — 2026-12-02)

- **DEC-PLG-017 [APPROVED]:** Desenvolver a integração Meu Pluggy BYOC utilizando mocks, homologar individualmente quando expressamente autorizado e manter a ativação para convidados bloqueada até esclarecimento contratual.
- **DEC-PLG-019 [APPROVED]:** Dados externos privados por padrão ao proprietário da integração; compartilhamento em espaço PJ exige autorização explícita, aviso de dados expostos e validação adequada da titularidade empresarial (bloqueio conservador na ausência de evidência).
- **DEC-PLG-020 [APPROVED]:** Descontinuação definitiva do OFX por remoção imediata dos endpoints e UI após comprovação de ausência de dependências externas e compatibilidade Web/Mobile (substitui/*supersedes* a proposta anterior de janela transitória `HTTP 410 Gone`).
- **DEC-PLG-021 [APPROVED]:** Criptografia dedicada de credenciais Pluggy via `PLUGGY_ENCRYPTION_KEY` (segregada da `APP_KEY`), com versionamento de chaves, rotação segura, recriptografia, recuperação, proteção de backups e invalidação de tokens/caches antigos.

## Adendo do proprietário — 2026-12-02 (CP-01.1.1)

- **DEC-PLG-022 [APPROVED] — Alternativa C do roadmap.** Executar uma POC isolada do Meu Pluggy com mocks antes da descontinuação definitiva do OFX. A aprovação ratifica a sequência estratégica. A execução da POC exige autorização específica e conclusão aprovada do CP-01.1.2 após confirmação independente do CP011-FIND-001.
- **CP-01.1 [APPROVED — SUBJECT TO INDEPENDENT REVIEW].** O proprietário aprovou a extração com Gate GREEN e autorizou exclusivamente a revisão independente CP-01.1.1.
- **CP-01.1.2 [PENDING_INDEPENDENT_REVIEW_AND_OWNER_AUTHORIZATION].** Investigar e propor critérios de aceite no CP-01.1.1. A implementação depende de autorização posterior do proprietário.
- **[BLOCKED].** POC Meu Pluggy, Gate Operacional OFX, Gate de Homologação Individual e Gate Contratual para Convidados.

O adendo atualiza a sequência das decisões DEC-PLG-011 e DEC-PLG-020. Os registros de checkpoints anteriores documentam as decisões vigentes nas respectivas datas.
