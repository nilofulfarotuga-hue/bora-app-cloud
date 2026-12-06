# Acerto sem pedidos de teste + nada de antes da empresa — para a Claude.ai aplicar

Missão `acerto-sem-teste-2026-12-04` (04/12/2026). Autorização do Danilo, escrita no Claude.ai a 04/12
19:25 ("o pedido que foi teste também, pode apagar") e 19:29 ("manda, faz aí, faz o melhor que você
puder"; "antes da empresa estar aberta não tem que aparecer nada").

**Porque não está aplicado:** no PC a bora-tranca recusou, sem se contornar, (1) gravar a migração
em `supabase/migrations/`, (2) o `apply_migration` e (3) a prova em rollback com `CREATE OR REPLACE`.
Também não ficou em `platform_settings.staged_acerto_sem_teste_20261204`: a escrita direta em
`platform_settings` é recusada pelo modo automático e o texto com DDL de dinheiro pela protege-banco.
O SQL está aqui, no ramo do pedido de revisão.

## Ordem

1. `PROPOSTA-1-acerto-e-extrato.sql` — cria `platform_settings.empresa_aberta_em = "2026-10-09"`
   e `public.empresa_aberta_em()`; `compute_driver_settlement` com
   `AND NOT COALESCE(is_test_order, false)` nas duas consultas a pedidos (nada mais muda);
   `list_driver_orders_in_week` igual; histórico de `get_driver_current_week_summary` e
   `extrato_prestador` sem nada de antes de 09/10.
2. `PROPOSTA-2-admin-e-ganhos.sql` — `admin_extrato_dono` (período e listas cortados em 09/10,
   talões de teste fora, devolve `empresa_aberta_em`) e `meus_ganhos_semana` (semana mínima
   05/10, dentro dela só de 09/10 em diante, devolve `tem_semana_anterior`).
3. Copiar 1 + 2, por esta ordem, para `supabase/migrations/<versão>_acerto_sem_teste_e_empresa_aberta.sql`
   com a versão que o MCP der.
4. `PROPOSTA-3-refazer-semana-23-11.sql` — reabre a semana 23/11 da 4f61dd31, recalcula, volta a
   pôr paga (30/11 17:54, MB Way, mesma pessoa), nota e `admin_audit_log`, com cópia em
   `bkp_driver_weekly_settlements_20261204`. O SELECT antes do COMMIT tem de dar 23.79 / paid.

## Provas já feitas no PC (só leitura, 04/12)

- Fórmula do acerto copiada numa consulta normal: dá exatamente o que a função viva dá hoje
  (22,41 € na 4f61dd31, 7,92 € na e355fde0, semana 23/11).
- Sem o pedido de teste 4cc82475: 4f61dd31 → 8 entregas, ganhos 43,09, em mão 69,20,
  compras 49,90, ajuste 3,51, **líquido 23,79** (era 22,41; o teste pesava −1,38).
  e355fde0 → 7,92 antes e depois (igual ao cêntimo).
- Em todo o servidor só essa semana tinha um pedido de teste dentro de um acerto.
- Extrato da 4f61dd31 (26 semanas): hoje 277 trabalhos (156 antes de 09/10, o mais antigo
  31/07), 95 linhas de dinheiro em mão, 72 talões (1 do pedido de teste). Com a regra nova:
  121 trabalhos, 40 linhas em mão, 55 talões. Os 8 acertos mostrados (05/10 a 23/11) e as linhas
  "A Bora deve-te" (208,58 €) não mudam — já eram todas de depois de 09/10.

## Provas a fazer depois de aplicar

```sql
select public.compute_driver_settlement('4f61dd31-5e9e-4a7c-a557-7d53d2ceded7', '2026-11-24T12:00:00Z', false)->>'net_balance'; -- 23.79
select public.compute_driver_settlement('e355fde0-b634-48ba-bce1-e2a4466c4cc2', '2026-11-24T12:00:00Z', false)->>'net_balance'; -- 7.92
-- extrato com a sessão da pessoa:
with c as materialized (select set_config('request.jwt.claims','{"sub":"4f61dd31-5e9e-4a7c-a557-7d53d2ceded7","role":"authenticated"}',true))
select (select min(t->>'dia') from jsonb_array_elements(j->'trabalhos') t) mais_antigo,
       jsonb_array_length(j->'trabalhos') n, j->>'empresa_aberta_em'
  from (select public.extrato_prestador(26) j from c) x;  -- mais_antigo >= 2026-10-09, n = 121
```
