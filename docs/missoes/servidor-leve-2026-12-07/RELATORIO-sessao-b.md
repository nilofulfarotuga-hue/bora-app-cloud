# Relatório da sessão B — missão servidor-leve-2026-12-07

A missão correu **duas vezes ao mesmo tempo** a 07/12 (a tarefa agendada disparou e alguém correu-a também à mão às 05:41 UTC). A sessão A fez este pedido de revisão (#121) e o `RELATORIO.md`. Esta é a sessão B: não abri um segundo pedido com o mesmo trabalho; juntei aqui só o que a A não tem, e fiquei a vigiar e a publicar o #121.

## O que correu mal (sessão B)

1. **Tranquei as tabelas principais ~3,5 min (05:58 → 06:01 UTC).** Para provar o Bloco 2 apliquei as regras novas numa transação que se desfazia no fim. O gateway do MCP caiu a meio e a sessão continuou viva no servidor a segurar `orders`, `drivers`, `products`, `restaurants` e `driver_transactions` com tranca exclusiva. Encontrei-a, cancelei-a (`pg_cancel_backend`), confirmei que nada ficou aplicado e que ninguém ficou à espera. Era madrugada (2 estafetas online), mas quem abriu a app nesse intervalo pode ter ficado a carregar. O script da sessão A (`prova_rls_rollback.sql`) faz o mesmo tipo de DDL: deixei-lhe um aviso no topo para não ser corrido.
2. Depois disso o servidor Supabase do MCP pediu uma confirmação (um `drop table` de apoio à prova) e, sem ninguém a responder, a ferramenta ficou bloqueada para o resto da sessão. Ficaram por fazer: a prova do Bloco 2, a medição "depois" do Bloco 1, a linha no `e2e_log` e a limpeza dos objetos de prova (lista abaixo).

## Correções ao relatório da sessão A

- **Quem aplicou o Bloco 1 no servidor foi a sessão B**, não a Claude.ai: migração `20261207054501_posicao_estafeta_menos_escritas` às 05:45 UTC, com cópia das funções antigas em `bkp_funcoes_posicao_20261207`. Antes de aplicar testei os 5 casos em produção numa transação desfeita (parado 10 s → não grava; 55 m em 10 s → grava; 500 m em 2 s → não grava; 30 s parado → grava; offline → grava).
- **`driver_transactions` TEM regras repetidas** (o aviso do Supabase lista `driver_transactions_select_admin` + `driver_transactions_self_read` no SELECT de `authenticated`). A proposta `PROPOSTA_v2_20261207_servidor_leve_b2_rls_com_driver_transactions.sql` junta as 5 tabelas (27 regras → 17), com o mesmo método da A (uma regra `authenticated` com tudo, uma `_anon` só com o que valia para anon). Verifiquei que nenhum outro papel sem "bypass" tem privilégios nestas 5 tabelas, por isso partir "TO public" em authenticated + anon é exato. Não se pode juntar tudo numa regra "TO public" com guarda de papel: o anon não pode executar `parceiro_minhas_lojas()`/`equipa_pode()` e o Postgres recusaria o pedido em vez de devolver 0 linhas.
- **Prova sem trancas:** `prova_bloco2_sem_trancas.sql` não faz DDL. Guarda as regras novas numa tabela de apoio e compara, para cliente `4abf0e49…`, Valdemir `e355fde0…`, parceiro `6d9a1fe4…` e anónimo, as linhas que passam em SELECT/UPDATE/DELETE/INSERT com as regras de hoje e com as novas. Tem de devolver `diferentes = {}`.

## Medições que a sessão B tirou

- `driver_locations`: 169 069 → 169 080 escritas entre ~05:41 e 05:44 UTC (antes do travão). Depois: por medir.
- Edge logs 02:40–05:40 UTC: `get_setting` 1 569 (a instância da app mais faladora fez 189, uma a cada 57 s); `platform_settings` 1 105, das quais 686 de uma Edge Function Deno a cada ~16 s — muito provavelmente a `decidir` (362 chamadas em 3 h, com `decisor_itens_pendentes`/`decisor_preencher_resultados`).
- Robôs que a A não listou: clientes Dart puros (`dart:io`, sem supabase-flutter) em `176.223.59.3` e `89.180.57.105` a ler `orders` de 10 em 10 s (~1 000 cada em 3 h) — parece um robô de impressão/balcão. E `curl` na VPS a chamar `rpc/cortex_list_approved_pids` de 11 em 11 s.

## Para a Claude.ai (por MCP)

1. Limpar, se existirem: `drop function if exists public._prova_rls_20261207(text);` (faz DDL, não correr) e `drop table if exists public.bkp_prova_rls_20261207;`.
2. Correr `prova_bloco2_sem_trancas.sql`; com `diferentes = {}`, aplicar a PROPOSTA_v2 (fora de horas de ponta: o DROP/CREATE POLICY tranca as tabelas por instantes).
3. Medir o Bloco 1: `select now(), n_tup_ins+n_tup_upd from pg_stat_user_tables where relname='driver_locations';` duas vezes com 10 min de intervalo.
4. Escrever a linha no `e2e_log` (fluxo `servidor-leve-2026-12-07`).
