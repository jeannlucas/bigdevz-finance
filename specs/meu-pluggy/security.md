# Especificação de Segurança e Isolamento Multi-Tenant — Meu Pluggy BYOC

---

## 1. Segurança de Credenciais e Tokens
1. **Proibição de Credenciais Globais (`DEC-PLG-006`):** Nenhuma variável `PLUGGY_CLIENT_ID` ou `PLUGGY_CLIENT_SECRET` existirá em `.env` ou `config/`. Apenas configurações operacionais (`PLUGGY_API_BASE_URL`, `PLUGGY_SYNC_ENABLED`, `PLUGGY_HTTP_TIMEOUT`).
2. **Armazenamento Criptografado em Repouso:**
   - `pluggy_connections.client_id` e `pluggy_connections.client_secret` utilizam criptografia dedicada com `PLUGGY_ENCRYPTION_KEY` (AES-256-GCM / cipher autenticado com versionamento de chave, conforme `DEC-PLG-021`, *superseding* o uso anterior de `APP_KEY` / cast `'encrypted'`).
   - Campos marcados com `#[Hidden]` no Model; o frontend **nunca** recebe `client_secret` de volta (apenas `has_credentials: bool` e últimos 4 caracteres do `client_id` mascarado).
3. **Proteção de Tokens Temporários (`apiKey` 2h):**
   - **Proibido texto puro em cache persistente:** Como o projeto usa `CACHE_STORE=database` (tabela `cache` no PostgreSQL), a `apiKey` retornada por `POST /auth` **deve ser armazenada criptografada** (`Crypt::encryptString($apiKey)`) com TTL de 110 minutos.
   - Chave de cache estritamente isolada: `pluggy:api_key:user:{user_id}:conn:{connection_id}`.
4. **Rotação de Chaves e Backups:**
   - Substituição de credenciais pelo usuário invalida imediatamente o cache (`Cache::forget(...)`) e incrementa `credentials_version` para abortar jobs antigos em execução.
   - Rotação de `PLUGGY_ENCRYPTION_KEY` utiliza `key_version` por registro e `PLUGGY_ENCRYPTION_PREVIOUS_KEYS` para recriptografia em lote sem perda de acesso.
   - Backups (`scripts/backup-production.sh`) já protegem o dump; sem `PLUGGY_ENCRYPTION_KEY`, os segredos no dump permanecem ilegíveis.
5. **Sanitização de Logs e Exceções:**
   - `PluggyHttpClient` nunca loga headers (`X-API-KEY`), payloads de `POST /auth` ou mensagens de exceção brutas do Guzzle contendo tokens. Erros externos são mapeados para códigos internos sanitizados.

---

## 2. Isolamento Multi-Tenant e Matriz de Permissões

| Operação | Dono da Conexão (`user_id`) | Admin do Space (`PJ`) | Financeiro (`PJ`) | Operador / Contador (`PJ`) |
| :--- | :---: | :---: | :---: | :---: |
| Cadastrar / Editar / Excluir Credenciais Pluggy | **Permitido** | Negado (se não for dono) | Negado | Negado |
| Cadastrar / Remover `Item ID` | **Permitido** | Negado (se não for dono) | Negado | Negado |
| Vincular Conta Externa → `Account` do Space | **Permitido** (se Admin/Fin no Space) | Negado (sem acesso à conexão do outro) | Negado (sem acesso à conexão do outro) | **403 Forbidden** |
| Visualizar Saldo Externo & Caixa de Entrada da Conta | **Permitido** | **Permitido** (leitura da conta do Space) | **Permitido** | Somente leitura (Contador) / Negado (Operador) |
| Conciliar / Ignorar Transações na Caixa de Entrada | **Permitido** (se Admin/Fin no Space) | **Permitido** | **Permitido** | **403 Forbidden** |
| Desvincular Conta Externa de uma `Account` do Space | **Permitido** | **Permitido** (admin pode desconectar vínculo de seu Space) | Negado | **403 Forbidden** |

### Regras de Ciclo de Vida de Membros e Espaços
- **Remoção de membro ou alteração de papel para Operador/Contador:** Antes de cada execução do job `pluggy:sync` e em cada requisição HTTP, o sistema valida se o `pluggy_connections.user_id` ainda pertence ao `space_id` do vínculo com papel `administrador` ou `financeiro`. Caso contrário, o vínculo é **automaticamente pausado (`is_active = false`)** com registro em `pluggy_sync_logs`, impedindo importação não autorizada para aquele espaço.
- **Exclusão de usuário ou espaço:** Invalida cache de token, encerra vínculos e preserva movimentações financeiras já conciliadas (audit trail intacto).
- **Prevenção de IDOR/BOLA:** Endpoints de credenciais/items verificam `user_id === Auth::id()` (retornando `404`). Endpoints de contas/caixa de entrada verificam `$this->space($request, $space)` + `Account::where('space_id', $spaceModel->id)->findOrFail(...)`.


---
## Adendo CP-00.3 — Remediação de Segurança
Ver especificação consolidada em `remediation/CP-00.3-SECURITY-CHANGES.md`:
- Isolamento estrito PF→PJ (`AUD-PLG-001`): dados externos nascem privados ao dono; vínculo PJ exige consentimento explícito e bloqueio conservador se titularidade não for comprovável.
- Revogação em voo (`AUD-PLG-002`): incremento transacional de `authorization_version`/`connection_generation` + revalidação sob lock antes de persistir.
- Criptografia e sanitização (`AUD-PLG-009`): chave dedicada/rotação com `APP_PREVIOUS_KEYS`, `cache_generation` e allowlist estrita em DTOs, logs e exceções.
