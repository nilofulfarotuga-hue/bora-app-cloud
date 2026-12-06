# B14 + B15 sem apagar nada — partes por ordem de aplicação

Ordem da Claude.ai (06/12/2026 21:15): a ronda das 20:25 tentou aplicar a parte 1 do B14 e o
Supabase pediu confirmação humana por causa do DROP da `wallet_credit_generic` de 5 parâmetros;
nada ficou aplicado (e2e_log 24304). Estas partes substituem as duas PROPOSTA de 05/12
(`PROPOSTA_20261205_nota90_b14_presente_cartao.sql` e
`PROPOSTA_20261205_nota90_b15_tempos_justos_garantia.sql`, agora marcadas "SUBSTITUÍDA, NÃO
APLICAR" no topo). **Nada foi aplicado em produção.**

⚠️ ISTO MEXE EM PAGAMENTO/DINHEIRO (B14 parte 2 e 3: cartão-presente e Carteira; B15 parte 3:
tokens da garantia). Autorização do Danilo: 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o
dinheiro aí") e adendo 3 das 10:27. Tudo nasce DESLIGADO.

## O que mudou face a 05/12

- **Nenhum DROP** (função, gatilho, tabela, política, índice, coluna, restrição) e **nenhum
  REVOKE de coisa que já exista**. Só há `revoke all ... from public, anon, authenticated` em
  funções e tabelas NOVAS, criadas nas próprias partes (no Supabase nascem abertas).
- **Carteira:** a `wallet_credit_generic(uuid, integer, text, text, text)` de produção (lida a
  06/12 com `pg_get_functiondef`: só aceita cashback, referral e admin_grant; só postgres e
  service_role a chamam) **fica igual**, e a restrição `wallet_transactions_kind_check` também.
  O cartão credita pela função NOVA `public.wallet_credit_gift_card(p_user_id, p_amount_cents,
  p_reason, p_idempotency_key)`: mesma lógica da de produção (soma ao `client_wallets` e
  acrescenta uma linha em `wallet_transactions`), chave obrigatória `gift_card:<id do cartão>`,
  tipo `adjustment` (o tipo `gift_card` não existe na restrição de hoje e acrescentá-lo
  obrigava a apagar a restrição). Fechada a anon/authenticated, só `service_role`.
- **B15:** gatilhos em `orders` criados só se não existirem (`DO $$ ... if not exists (select 1
  from pg_trigger where tgname = ... and tgrelid = 'public.orders'::regclass) ...`); o resto já
  era `CREATE OR REPLACE` / `IF NOT EXISTS`.
- **Crons:** `cron.schedule` pelo nome (o pg_cron 1.6.4 de produção atualiza o trabalho com o
  mesmo nome); já não se tira nenhum trabalho antes.
- **Edge Functions** `cartao-presente-pagamento` e `cartao-presente-confirmar`: não mudam
  (nunca chamaram a carteira; só a função SQL `cartao_presente_resgatar` credita).

## As partes

Impressão digital = `md5sum` do ficheiro (texto com fim de linha LF, tal como está no repo).
Todas estão em `supabase/migrations/`. Cada parte é idempotente (pode correr duas vezes).

| Parte | Ficheiro | md5 | O que faz | Rollback |
|-------|----------|-----|-----------|----------|
| B14.1 | `PROPOSTA_20261206_nota90_b14_parte1_presente.sql` | `4700fc88dcdc1666b035e2b8630412be` | 13 definições (interruptores `feature_enviar_presente` e `feature_cartao_presente` = false), leituras de definições `_b14_cfg_*`, tabela `pedido_presentes` (RLS + 2 políticas se não existirem) e as funções do "enviar como presente". Não mexe em dinheiro. | Desligar `feature_enviar_presente`. Esquema: `REVERTER_b14.sql` |
| B14.2 | `PROPOSTA_20261206_nota90_b14_parte2_cartao_tabelas_carteira.sql` | `0a5f56c7fc423160e373bc0460ff7809` | DINHEIRO. Função NOVA `wallet_credit_gift_card` (só service_role), tabelas `cartoes_presente` e `cartao_presente_tentativas` (RLS + 4 políticas se não existirem). Ao aplicar não credita nada. | `REVERTER_b14.sql` (a carteira nunca é mexida) |
| B14.3 | `PROPOSTA_20261206_nota90_b14_parte3_cartao_funcoes.sql` | `f82fff7483b3133c8b349a134283d307` | DINHEIRO. As funções do cartão-presente (servidor, cliente, crons, painel, devoluções vistas na Stripe). `cartao_presente_resgatar` credita pela `wallet_credit_gift_card`. | Desligar `feature_cartao_presente`. Esquema: `REVERTER_b14.sql` (recusa com cartões pagos por resgatar) |
| B14.4 | `PROPOSTA_20261206_nota90_b14_parte4_crons.sql` | `50da23d506d7b2058e63b25f088063bc` | Os 4 crons (`cartao-presente-devolucoes-stripe`, `-expirar`, `-confirmar-pendentes`, `presentes-rgpd-limpeza`). | `REVERTER_b14.sql` passo 1 (tira os 4) |
| B15.1 | `PROPOSTA_20261206_nota90_b15_parte1_tabelas_promessa.sql` | `8c1e81bfd04a580a4105efd0841d8d91` | Definições (`feature_tempos_justos`, `feature_garantia_pontualidade` = false), 6 tabelas (RLS + 6 políticas se não existirem), ajudantes, robô dos tempos justos e cálculo da promessa (`promessas_entrega` aberta a anon de propósito: app antes do login). | `REVERTER_b15.sql` |
| B15.2 | `PROPOSTA_20261206_nota90_b15_parte2_gatilhos_pedido.sql` | `e78d5b8ea0efe3f3804996ca2d54003d` | Funções dos gatilhos e os 4 gatilhos `zzzzz_pedido_promessa_*` em `orders`, cada um só se ainda não existir. Nunca fazem falhar um pedido. | `REVERTER_b15.sql` passo 2 (tira os 4 gatilhos) |
| B15.3 | `PROPOSTA_20261206_nota90_b15_parte3_garantia_painel_crons.sql` | `f7a775b22e4377a617a31a7c1a966847` | DINHEIRO. Garantia de pontualidade (200 tokens por `add_tokens`, desligada), 3 funções do painel, 2 crons, linha nova no `fecho_contabilista_extras` (CREATE OR REPLACE da que lá está, mesma assinatura, só se a linha ainda não estiver). | Desligar `feature_garantia_pontualidade`. `REVERTER_b15.sql` passos 1, 3 e 4 |

Ficheiros só para desfazer ou provar (NÃO se aplicam com as partes; os REVERTER podem apagar):

| Ficheiro | md5 | Para quê |
|----------|-----|----------|
| `REVERTER_b14.sql` | `7722294354fe7c4a0b31db5c104ab7f1` | Desfaz as 4 partes do B14. Recusa correr com cartões pagos por resgatar. Linhas da carteira ficam. |
| `REVERTER_b15.sql` | `17aa2059132d72972fd219e3d3f19127` | Desfaz as 3 partes do B15 (crons, gatilhos, linha do fecho, funções, tabelas). Tokens já dados ficam. |
| `PROVA_EM_ROLLBACK_b14.sql` | `a9922120dd0e64a1afcb764447836ef6` | Depois de aplicar: trocar os 3 uuid e correr. Acaba em exceção com `RESULT TUDO CERTO` e não deixa nada escrito. |
| `PROVA_EM_ROLLBACK_b15.sql` | `2e7c125b450a47d91ba310abc025321a` | Depois de aplicar: correr. Acaba em exceção com `RESULT TUDO CERTO \| pedidos_na_prova=2 ...` e não deixa nada escrito. |

## Provas locais (Postgres 16 do contentor, bases descartáveis)

- `correr_prova_b14.sh` → `saida_prova_b14.txt`: 256 OK. 0 DROP nas partes; cada REVOKE é de
  objeto novo; reverter recusa com cartão pago e deixa o esquema igual ao de antes; aplicar 2
  vezes = mesma fotografia do esquema; comparado com a PROPOSTA de 05/12 só mudam
  `wallet_credit_generic` (fica a de produção), a restrição dos tipos (fica a de produção),
  `wallet_credit_gift_card` (nova) e o corpo de `cartao_presente_resgatar`; afirmações do bloco,
  do revisor e das correções de 06/12; `PROVA_EM_ROLLBACK_b14.sql` dá `RESULT TUDO CERTO` sem
  deixar nada escrito; corridas (12 resgates do mesmo cartão → 1; C5: 8 créditos com a mesma
  chave → 1 creditou, 7 "já creditado", 0 erros); reverter com dinheiro creditado deixa as
  linhas da carteira intactas.
- `correr_prova_b15.sh` → `saida_prova_b15.txt`: 130 OK. 0 DROP; reverter deixa o esquema
  igual; aplicar 2 vezes = mesma fotografia; os 4 gatilhos uma vez cada; **igual à PROPOSTA de
  05/12 em tudo** (funções com corpo e permissões, tabelas, colunas, índices, políticas,
  gatilhos, definições); afirmações do bloco; prova do revisor de dinheiro (corrida da garantia);
  `PROVA_EM_ROLLBACK_b15.sql` dá `RESULT TUDO CERTO` e não deixa nada escrito.
- Teste Dart `test/nota90_b14_b15_sem_drop_test.dart`: lê as partes e confere 0 DROP, REVOKE só
  em objetos novos, nada existente trocado, gatilhos/políticas só se não existirem,
  interruptores desligados, zonas protegidas de fora e os md5 desta tabela.

## Depois de aplicar

1. B14: deploy das Edge `cartao-presente-pagamento` e `cartao-presente-confirmar` (as de hoje
   no repo; não mudaram), `PROVA_EM_ROLLBACK_b14.sql` com 3 contas reais, prova real com 1
   cartão de 5 €, e só então ligar os interruptores.
2. B15: `PROVA_EM_ROLLBACK_b15.sql`; ligar `feature_tempos_justos` primeiro; a garantia só
   depois de 7 dias de robô e 85% a horas.
