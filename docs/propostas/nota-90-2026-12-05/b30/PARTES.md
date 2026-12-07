# B30 "Levantar já" — partes por ordem de aplicação (para a Claude.ai aplicar)

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO. Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo
fazer o que mexe com o dinheiro aí"). **Nada foi aplicado em produção** (MCP Supabase só com
SELECT). Tudo nasce DESLIGADO (`feature_levantar_ja = false`).

Feito segundo a ordem da Claude.ai de 06/12/2026 21:15: **nenhum DROP** (função, gatilho, tabela,
política, índice, coluna, restrição), **nenhum REVOKE de coisa que já exista** (só das funções e
da tabela NOVAS destas partes), nenhuma assinatura mudada (a única função que já existia,
`compute_driver_settlement`, é `CREATE OR REPLACE` com a MESMA assinatura), políticas criadas
só se não existirem (`DO $$ ... if not exists ...`). Cada parte é idempotente (a prova corre-as
duas vezes).

Impressão digital = `md5sum` do ficheiro (fim de linha LF, como no repo).

| Parte | Ficheiro (em `supabase/migrations/`) | md5 | O que faz |
|---|---|---|---|
| 1 | `PROPOSTA_20261206_nota90_b30_parte1_tabela_definicoes.sql` | `6079ddf19f3d3454daee7edb2abd5214` | 4 definições (`feature_levantar_ja`=false, `levantar_ja_minimo_cents`=1000, `levantar_ja_prazo_horas`=24, `levantar_ja_stripe_ligado`=false), tabela nova `levantamentos_ja` (RLS + 2 políticas de leitura) e coluna nova `driver_weekly_settlements.levantado_ja`. Não mexe em valores. |
| 2 | `PROPOSTA_20261206_nota90_b30_parte2_acerto_desconta.sql` | `56aefa16155de04fed2f0d1312d3ee3e` | DINHEIRO. `compute_driver_settlement` (mesma assinatura) desconta o que já foi levantado na semana. Sem levantamentos o resultado é igual ao de hoje (provado para 6 estafetas). |
| 3 | `PROPOSTA_20261206_nota90_b30_parte3_funcoes.sql` | `e6b1f3d687299e6dbb876cbdd1c60371` | DINHEIRO. 15 funções novas: estafeta (`levantar_ja_saldo`, `levantar_ja_pedir`), Stripe só `service_role` (`levantar_ja_stripe_preparar`, `levantar_ja_stripe_resultado`), painel (`admin_levantar_ja_resumo/listar/marcar_pago/recusar/voltar_fila`) e 6 ajudantes internos fechados. Recusar regrava o acerto da semana (o valor volta, mesmo depois do fecho de segunda). |

Depois de aplicar as 3: correr `docs/propostas/nota-90-2026-12-05/b30/PROVA_EM_ROLLBACK_b30.sql`
(md5 `1067265dd98eb47922406a40a4887c90`) com o `user_id` de um estafeta de teste aprovado e de um
admin. Acaba em exceção `RESULT TUDO CERTO | levantado=10.00 ...` e não deixa nada escrito.

Ficheiros que NÃO se aplicam com as partes:

| Ficheiro | md5 | Para quê |
|---|---|---|
| `REVERTER_b30.sql` | `3ad10e3d358e06eb3b220ea6c148d743` | Parar (passo 1, sem apagar) e desfazer (passos 2–4, em comentário; apagam). |
| `PROVA_EM_ROLLBACK_b30.sql` | `1067265dd98eb47922406a40a4887c90` | Prova em produção depois de aplicar (sempre em rollback). |
| `supabase/functions/_propostas/levantar-ja-2026-12-06/index.ts` | `efe99040035344c90ce44e22607113b8` | Edge Function da Stripe Connect (publicar como `levantar-ja`, verify_jwt=true) SÓ quando se quiser ligar `levantar_ja_stripe_ligado`. Sem ela, tudo vai para a fila do painel. Erro incerto da Stripe (rede, timeout, 5xx): repete uma vez com a mesma chave de idempotência e, se continuar incerto, deixa em `a_transferir` (não vai para a fila; o admin confere na Stripe antes de "Voltar para a fila"). |

## Prova local

`bash docs/propostas/nota-90-2026-12-05/b30/correr_prova.sh` (Postgres 16 do contentor,
`service postgresql start`). Saída em `saida_prova.txt`; contas à mão em `DINHEIRO.md`.

## Depois de aplicar (Claude.ai)

1. `select key, value from platform_settings where key like '%levantar_ja%';` → 4 linhas, interruptor `false`.
2. `select count(*) from levantamentos_ja;` → 0.
3. Prova em rollback acima → `RESULT TUDO CERTO`.
4. `get_advisors` (segurança) sem avisos novos para `levantamentos_ja`.
5. Só depois de o Danilo ver o painel "Levantar já (entregadores)": ligar `feature_levantar_ja`.
