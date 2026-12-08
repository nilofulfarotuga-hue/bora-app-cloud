-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/20261204083000_claude_mes_todo_painel.sql (igual ao de produção ignorando comentários e espaços).
-- 04/12/2026 (missão claude-mes-todo-2026-12-04, B2/B5). Regra do Danilo de 04/12: tudo pelo Claude,
-- Haiku no automático, Sonnet para clientes e para a conversa com o Danilo. Não mexe em dinheiro da app.
--
-- 1) ia_robos_regra: o perfil novo claude-so-ronda (rotinas automáticas do Hermes) é interno; o
--    claude-so-decisao passa a ser só a conversa com o Danilo (uma pessoa) -> classe 'pessoas'.
-- 2) admin_credito_claude_hoje: o gasto de hoje por robô passa a dizer o modelo usado (painel /admin/motores).

insert into public.ia_robos_regra (robo, classe, nota)
values ('claude-so-ronda', 'interno', '04/12/2026: rotinas automaticas do Hermes (combo ronda do OmniRoute) em Haiku')
on conflict (robo) do update set classe = excluded.classe, nota = excluded.nota, atualizado_em = now();

update public.ia_robos_regra
   set classe = 'pessoas',
       nota = '04/12/2026: so a conversa do Emerson com o Danilo (Telegram) e tarefas complexas; Sonnet',
       atualizado_em = now()
 where robo = 'claude-so-decisao';

create or replace function public.admin_credito_claude_hoje()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public', 'pg_temp'
as $function$
declare
  v_estado jsonb;
  v_cfg    record;
  v_hoje   date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if not public.is_admin() then raise exception 'so o administrador'; end if;
  v_estado := public.ia_claude_pode(1, 'edge-amigo');
  select * into v_cfg from public.ia_racao where id = 1;
  return jsonb_build_object(
    'saldo_usd', v_estado -> 'resta_usd',
    'racao_hoje_usd', v_estado -> 'racao_hoje_usd',
    'racao_automatica_usd', v_estado -> 'racao_automatica_usd',
    'racao_fixa_usd', v_cfg.racao_dia_usd,
    'reserva_clientes_pct', v_cfg.reserva_clientes_pct,
    'emerson_teto_dia_usd', v_cfg.emerson_teto_dia_usd,
    'gasto_hoje_usd', v_estado -> 'gasto_hoje_usd',
    'dias_ate_proximo', v_estado -> 'dias_ate_proximo',
    'proximo_credito', (select value #>> '{}' from public.platform_settings where key = 'claude_proximo_credito'),
    -- 04/12/2026: uma linha por robo e modelo (Haiku / Sonnet / Opus)
    'por_robo_hoje', (select coalesce(jsonb_agg(x order by x.usd desc), '[]'::jsonb) from (
        select coalesce(g.perfil, g.robo) as robo, coalesce(r.classe, 'interno') as classe, g.modelo,
               round(sum(g.custo_usd), 4) as usd, count(*) as chamadas
          from public.ia_gastos g
          left join public.ia_robos_regra r on r.robo = coalesce(g.perfil, g.robo)
         where (g.quando at time zone 'Europe/Lisbon')::date = v_hoje and g.modelo like 'claude-%'
         group by 1, 2, 3) x));
end $function$;
