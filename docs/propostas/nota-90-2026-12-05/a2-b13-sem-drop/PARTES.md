# A2 e B13 sem DROP (06/12/2026)

Ordem da Claude.ai (06/12 21:15): o Supabase pediu confirmação humana ao aplicar uma
PROPOSTA por causa de um DROP. Não pode haver confirmação a pedir ao Danilo, por isso as
PROPOSTAs ainda por aplicar ficam sem DROP, sem ALTER FUNCTION e sem REVOKE sobre objetos
que já existem em produção. Nada foi aplicado em produção. Os interruptores continuam
`false` (`feature_convite_link`, `feature_pedido_grupo`).

## Partes, pela ordem de aplicação

As duas são independentes; esta é a ordem recomendada. Cada uma é idempotente
(aplicada 2 vezes na base local, sem erro e sem mudar nada à 2.ª).

| # | Ficheiro | md5sum | O que faz |
|---|----------|--------|-----------|
| 1 | `supabase/migrations/PROPOSTA_20261205_nota90_a2_convite_link.sql` | `df3aeeac401e4f322498b7d9774d7ea3` | Convite por link (5 € + 5 € em tokens, tetos e antifraude). MEXE EM DINHEIRO: autorizado pelo Danilo a 05/12/2026 10:02 (ver `a2/DINHEIRO.md`). |
| 2 | `supabase/migrations/PROPOSTA_20261205_nota90_b13_pedido_grupo.sql` | `f5ee3ae9f154ca937c3843031b16f7da` | Pedido em grupo: 3 tabelas novas, funções novas, interruptor desligado. |

Conferidas e sem mudança (já não tinham DROP nem REVOKE):

| Ficheiro | md5sum |
|----------|--------|
| `supabase/migrations/PROPOSTA_20261205_nota90_b11_pedido_ecra_bloqueado.sql` | `7aeb29afeea53830ca751f7fb68f292c` |
| `supabase/migrations/PROPOSTA_20261205_nota90_b01_visual_v2.sql` | `25e0de669d489f82ca1e4211b995c64d` |

## O que mudou

A2:
- `drop policy if exists` + `create policy` (referral_antifraude, referral_aparelhos) passou
  a `DO $$ ... if not exists (select 1 from pg_policies ...) then create policy ... end if; $$`.
- `alter table referral_invites drop constraint if exists referral_invites_premio_estado_check`
  + `add constraint` passou a `DO $$` que só cria a regra se não existir em `pg_constraint`.
- Saíram os REVOKE sobre `fn_referral_reward_on_first_delivery()` e
  `client_register_with_referral(text)`, as duas únicas funções da proposta que já existem
  em produção. SELECT de 06/12 em `pg_proc` (só leitura): a primeira tem
  `{postgres, service_role}`, a segunda `{postgres, service_role, authenticated}`. Nenhuma
  está aberta a `anon` nem a `public`, logo o REVOKE não mudava nada; o `CREATE OR REPLACE`
  guarda as permissões. Mesma assinatura e mesmo tipo de retorno de produção
  (`trigger` e `referral_invites`): nenhuma assinatura muda.
- Os REVOKE que ficam são todos sobre funções e tabelas NOVAS desta proposta (nada disso
  existe em produção: SELECT de 06/12 a `pg_proc`/`pg_class`/`pg_policies` devolveu vazio).

B13:
- Os 3 `drop policy if exists` + `create policy` passaram a `DO $$ ... if not exists ... $$`.
- Saiu `drop function if exists public._pedido_grupo_estado(text, timestamptz, timestamptz)`:
  essa versão de 3 argumentos só existiu em rascunhos, nunca em produção (nenhuma função
  `pedido_grupo` existe lá), e todas as chamadas usam a de 5 argumentos.
- O REVOKE nas tabelas `pedido_grupo*` fica: são tabelas novas criadas no próprio ficheiro.

Os REVERTER continuam a poder ter DROP (não se aplicam por migração).

## Provas

- Base local (Postgres do contentor), `bash docs/propostas/nota-90-2026-12-05/a2/correr_prova.sh`
  e `bash docs/propostas/nota-90-2026-12-05/b13/correr_prova.sh`: as duas acabam com exit 0,
  PROPOSTA aplicada 2 vezes, todas as afirmações OK, sem nenhum FALHOU; na A2 o bloco em
  rollback não deixa nada escrito e o REVERTER (só funções e completo) passa. Saídas em
  `a2/saida_prova.txt` e `b13/saida_prova.txt` (as linhas OK são iguais às de antes).
- `test/nota90_propostas_sem_drop_test.dart`: lê todos os
  `supabase/migrations/PROPOSTA_2026120[56]*nota90_{a2,b11,b13,b01}*.sql` e falha com uma
  linha que comece por `drop`, um `drop constraint`, um `alter function`, ou um REVOKE
  sobre função/tabela que o ficheiro não cria.
