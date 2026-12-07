# B36 · Moeda da Guarda — partes por ordem de aplicação (para a Claude.ai)

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo: 05/12/2026 10:02. **Nada aplicado em
produção** (o MCP desta sessão só fez SELECT). Tudo nasce DESLIGADO (`feature_moeda_guarda=false`).

Regras cumpridas (ordem da Claude.ai, 06/12 21:15, para não haver confirmação a pedir ao Danilo):
**nenhuma vez a palavra "drop"** nas partes (nem em comentários), **nenhum REVOKE de coisa que já
exista** (só de tabelas e funções `moeda_*` criadas nas próprias partes), nenhuma assinatura
existente mudada. Cada parte é idempotente (corre 2 vezes sem erro).

Impressão digital = `md5sum` do ficheiro (texto LF, como está no repo).

| Ordem | Ficheiro | md5 | O que faz | Desfazer |
|---|---|---|---|---|
| 1 | `supabase/migrations/PROPOSTA_20261206_nota90_b36_parte1_moeda_guarda.sql` | `0617eafde9dbcb4bc2b3d4154eeb387e` | 8 definições (`feature_moeda_guarda=false` + 7 limites `moeda_*`, `on conflict do nothing`); 4 tabelas NOVAS com RLS (`moeda_lojas`, `moeda_codigos`, `moeda_movimentos`, `moeda_eventos`) e 2 políticas (o cliente vê as suas compras e códigos; só se não existirem); funções novas do cliente, da loja e do painel. Ao aplicar não mexe em dinheiro nenhum. | desligar `feature_moeda_guarda`; esquema: `REVERTER_b36.sql` |
| 2 | `supabase/migrations/PROPOSTA_20261206_nota90_b36_parte2_acerto.sql` | `04d3a7d74f8717fe89b0d16903ebc31f` | DINHEIRO. **Primeiro a GUARDA**: só continua se o corpo de `compute_partner_weekly_settlement` em produção for o lido a 06/12 (md5 do corpo `c75aae3e25447d8577574cc9a964745f`) ou já o desta parte (`b026ae6f65b24c2f6077df1032c97a58`); senão pára com "B36 parte 2 PARADA" e nada entra. Depois: 2 colunas novas em `partner_weekly_settlements` (`add column if not exists`, padrão 0), 2 ajudantes novos e o `CREATE OR REPLACE` do acerto (mesma assinatura; corpo de produção + 4 acrescentos "nota-90 B36"). | `REVERTER_b36.sql` (repõe o corpo de 06/12 byte a byte) |

Ficheiros que NÃO se aplicam com as partes:

| Ficheiro | md5 | Para quê |
|---|---|---|
| `docs/propostas/nota-90-2026-12-05/b36/PROVA_EM_ROLLBACK_b36.sql` | `c33f48c410cae48b17d6593f000fc1a1` | Depois de aplicar: trocar os 4 valores `TROCAR-*` (loja parceira de teste, o dono dela, um cliente de teste que não é da loja, um admin) e correr. Acaba SEMPRE em exceção; certo = `RESULT TUDO CERTO`. Não deixa nada escrito. |
| `docs/propostas/nota-90-2026-12-05/b36/REVERTER_b36.sql` | `a3634523e62d6bf7267f3702210f8b0a` | Só para desfazer o esquema (este sim apaga). Recusa se houver compras ao balcão por acertar. |

⚠️ `REVERTER_b36.sql` TEM `DROP` (tira as funções, tabelas e definições `moeda_*`). Por isso, se um
dia for preciso, o Supabase vai pedir a mesma confirmação humana que travou o B14 (e2e 24304):
só se corre com o Danilo presente para confirmar. Para parar a Moeda sem apagar nada, chega
desligar `feature_moeda_guarda`.

## Se a GUARDA da parte 2 parar

Outra sessão mexeu no acerto do parceiro depois de 06/12. Refazer a parte 2 a partir do corpo de
hoje: guardar o `pg_get_functiondef` atual em `01_compute_producao.sql`, correr
`python3 docs/propostas/nota-90-2026-12-05/b36/gera_parte2.py <raiz>` (falha se algum dos 6
pedaços que troca tiver mudado), atualizar os dois md5 da guarda e correr `correr_prova.sh`.

## Provas locais (Postgres 16 do contentor; `correr_prova.sh` → `saida_prova.txt`, 74 afirmações OK)

1. Corpo do acerto copiado de produção confere (md5 `c75aae3e…`); partes aplicadas 2 vezes.
2. 74 afirmações de `prova_b36.sql` (contas à mão no `DINHEIRO.md`): desligado não regista;
   adesão (só dono/quem vê o dinheiro, só lojas parceiras); código que muda e só serve uma vez;
   metade do saldo; limites do dia por cliente e por loja; conta da própria loja recusada; a loja
   não lê saldo nem tabela; o acerto tem as 2 linhas certas e lojas sem compras ficam iguais ao de
   produção; painel; anular (só admin, devolve e retira tokens, recusa com tokens gastos ou acerto
   pago; com o acerto pendente já guardado, refaz a conta); o admin não liga loja que não aderiu; o cliente não vê quem da loja registou; bloqueio por códigos errados; tudo auditado; tokens só por `add_tokens`.
3. 0 "drop"; REVOKE só em objetos `moeda_*`.
4. GUARDA: com o corpo mudado a parte 2 pára e nada entra (nem as colunas).
5. `PROVA_EM_ROLLBACK_b36.sql` dá `RESULT TUDO CERTO` e a fotografia das tabelas fica igual.
6. `REVERTER_b36.sql` repõe o md5 `c75aae3e…` e não deixa função `moeda_*`.

## Depois de aplicar

1. `PROVA_EM_ROLLBACK_b36.sql` com contas de teste reais → `RESULT TUDO CERTO`.
2. Registar no e2e_log `passo='b36-moeda-guarda'` com a saída.
3. Só com o "vai" do Danilo: ligar `feature_moeda_guarda` (painel → Moeda da Guarda) e uma loja
   de teste aderir; compra real de teste com tokens; ver as 2 linhas no acerto da semana.
