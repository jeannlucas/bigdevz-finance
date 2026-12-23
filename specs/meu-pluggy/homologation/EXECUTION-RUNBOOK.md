# Runbook corrente — Preparação de homologação individual Meu Pluggy

## Ensaio local disponível no CP-01.HOM.0.2

Use um terminal interativo privado, PHP CLI 8.3 de 64 bits com BCMath, shell POSIX e `/bin/stty`. O comando deve rodar a partir do checkout completo ou dentro de um container interativo isolado com a cópia do checkout, sem rede externa, acesso a banco persistente ou compartilhamento com agentes. Um executável PHP local precisa conseguir ler os componentes puros da POC e Money por caminho relativo.

```sh
./specs/meu-pluggy/homologation/harness/prepare-local.sh
```

Revise os limites que o processo apresenta antes da confirmação. Digite `SIM` e informe somente valores sintéticos. O Item e a conta são UUIDs sintéticos, informados explicitamente pelo operador. Os campos entram pelo terminal sem eco, nunca por argumentos ou variáveis. O ensaio imprime `PREPARATION_ONLY` com zero requisições e zero registros, ou códigos resumidos de erro. Terminal inadequado, argumentos ou entrada incompleta falham antes de uma sessão. Ctrl+C durante a entrada cancela o ensaio. A configuração do terminal é restaurada na saída normal e no Ctrl+C verificado. Encerramento forçado pelo sistema, como SIGKILL, pode impedir a restauração.

O vault descarta logicamente seus campos quando a execução volta ao fluxo de encerramento do PHP. O processo termina no cancelamento por sinal. Cópias temporárias internas do PHP, do terminal e do sistema operacional ficam fora de uma garantia de apagamento físico. O ensaio não gera arquivos de credenciais, logs com o conteúdo, tokens ou conexões. Descarte as fixtures e certificados sintéticos da cópia de testes quando concluída a revisão.

## Condições para eventual sessão real

O comando acima é também o comando exato para o proprietário ensaiar o procedimento antes de uma decisão futura. A build atual preserva o bloqueio externo incondicional. O comando de uma sessão real dependerá de uma build explicitamente autorizada e de runbook futuro aprovado.

1. O titular usará sua própria conta e localizará no Dashboard as credenciais da sua aplicação. O titular escolherá um Item já autorizado, confirmará consentimento vigente e escolherá uma conta desse Item. O processo deverá interromper diante de informação insuficiente. [Guia Meu Pluggy](https://meu.pluggy.ai/api-guide) · [Uso pessoal](https://docs.pluggy.ai/en/docs/guides/meu-pluggy-personal-use)
2. Uma futura autorização humana separada deverá aprovar a sessão, o ambiente isolado e os limites internos. A sessão fica restrita a um Item, uma conta, até dez requisições incluindo auth, até duas páginas, 15.000 ms monotônicos e 1 MiB por resposta.
3. Zero retries automáticos. HTTP 429 e 503 terminam a sessão. Um Retry-After válido registra apenas a presença de solicitação de espera. O processo não agenda nova tentativa.
4. Interrompa com Ctrl+C. Qualquer falha de autorização, vínculo, formato, TLS ou prazo encerra o fluxo. Relatórios autorizados usam códigos fixos, contadores e indicação de amostra parcial, sem IDs, valores, transações, credenciais ou corpo bruto.

Disponibilidade real da API `PENDING_REAL_VALIDATION`. Chamadas reais, credenciais reais, homologação individual, Gate Operacional OFX e Gate Contratual para Convidados seguem `BLOCKED`.
