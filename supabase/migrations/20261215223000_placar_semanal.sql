-- Missão organograma-agentes-2026-12-15, bloco 13: vista do placar da "Melhoria da semana" (skill melhoria-semanal).
-- NÃO APLICAR entre 11:30-14:30 nem 18:30-22:30 (regra de 13/12). A Claude.ai aplica depois das 22:30.
-- Só leitura, sem dinheiro: 5 números por semana (segunda 00:00 a domingo 24:00 de Lisboa), últimas 12 semanas.
create or replace view public.placar_semanal
with (security_invoker = true) as
with semanas as (
  select (date_trunc('week', (now() at time zone 'Europe/Lisbon')) - make_interval(weeks => g)) as ini_local
  from generate_series(0, 11) g
), s as (
  select ini_local::date as semana,
         (ini_local at time zone 'Europe/Lisbon') as ini,
         ((ini_local + interval '7 days') at time zone 'Europe/Lisbon') as fim
  from semanas
), oks as (
  select fluxo, passo, max(created_at) as ult
  from public.e2e_log
  where created_at >= now() - interval '13 weeks' and estado in ('ok', 'feito')
  group by fluxo, passo
)
select
  s.semana,
  (select count(*) from public.e2e_log e
     left join oks o on o.fluxo = e.fluxo and o.passo = e.passo
   where e.created_at >= s.ini and e.created_at < s.fim
     and e.estado in ('falhou', 'erro', 'bloqueado')
     and (o.ult is null or o.ult <= e.created_at)) as erros_sem_ok,
  (select count(*) from public.despacho d
   where d.created_at >= s.ini and d.created_at < s.fim and d.estado = 'falhou') as despacho_falhado,
  (select coalesce(jsonb_object_agg(x.para, x.n), '{}'::jsonb) from (
     select d.para, count(*) as n from public.despacho d
     where d.created_at >= s.ini and d.created_at < s.fim and d.estado = 'falhou' group by d.para) x) as despacho_falhado_por_agente,
  (select round(coalesce(sum(g.custo_usd), 0)::numeric, 2) from public.ia_gastos g
   where g.quando >= s.ini and g.quando < s.fim) as gasto_ia_usd,
  (select round(coalesce(sum(g.poupado_usd), 0)::numeric, 2) from public.ia_gastos g
   where g.quando >= s.ini and g.quando < s.fim) as poupado_auto_usd,
  (select count(*) from public.livro_reclamacoes_registo r
   where r.recebida_em >= s.ini::date and r.recebida_em < s.fim::date)
  + (select count(*) from public.support_tickets t where t.created_at >= s.ini and t.created_at < s.fim)
  + (select count(*) from public.support_escalations x where x.created_at >= s.ini and x.created_at < s.fim) as reclamacoes,
  (select count(*) from public.orders o
   where o.delivered_at >= s.ini and o.delivered_at < s.fim and not coalesce(o.is_test_order, false)) as entregues,
  (select round(avg(extract(epoch from (o.delivered_at - o.created_at)) / 60)::numeric, 1) from public.orders o
   where o.delivered_at >= s.ini and o.delivered_at < s.fim and not coalesce(o.is_test_order, false)
     and o.delivered_at > o.created_at and o.delivered_at - o.created_at < interval '6 hours') as tempo_entrega_medio_min
from s;

comment on view public.placar_semanal is
  'Melhoria da semana (skill melhoria-semanal): erros sem ok, despacho falhado (total e por agente), gasto de IA e poupado do motor auto, reclamacoes (livro + tickets + escaladas), entregas e tempo medio de entrega. Semanas de Lisboa, 12 ultimas.';

-- Só para quem já lê estas tabelas: a vista corre com os direitos de quem consulta (security_invoker).
revoke all on public.placar_semanal from anon;
grant select on public.placar_semanal to authenticated, service_role;
