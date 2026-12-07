-- Aplicada em produção a 2026-12-04; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- 04/12/2026: regra nova do Danilo — tudo pelo Claude (nada gratis); o que o Haiku aguenta vai ao Haiku;
-- racao de 6,50 USD/dia para o credito (212,56 USD) chegar ao mes todo. Substitui a regra de 29/11 (interno so gratis).
update public.platform_settings set value = to_jsonb(212.56), updated_at = now() where key = 'claude_credito_atual_usd';
update public.platform_settings set value = to_jsonb('2026-12-04T07:35:00Z'::text), updated_at = now() where key = 'claude_credito_lido_em';
update public.platform_settings set value = to_jsonb(213.46), updated_at = now() where key = 'claude_credito_mensal_usd';
update public.platform_settings set value = to_jsonb('2027-01-03'::text), updated_at = now() where key = 'claude_proximo_credito';
update public.platform_settings set value = '[{"usd":99.10,"expira":"2026-12-29","origem":"Max 29/11"},{"usd":113.46,"expira":"2027-01-03","origem":"Ultra 03/12"}]'::jsonb, updated_at = now() where key = 'claude_credito_validade';
update public.platform_settings set value = jsonb_set(value, '{edge-decidir,modelo}', '"claude-haiku-5-5"'), updated_at = now() where key = 'claude_robos';
update public.ia_racao set racao_dia_usd = 6.50, atualizado_em = now() where id = 1;

CREATE OR REPLACE FUNCTION public.ia_claude_pode(p_prioridade integer, p_robo text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_credito   numeric := coalesce((select (value #>> '{}')::numeric from platform_settings where key = 'claude_credito_atual_usd'), 0);
  v_lido      timestamptz := coalesce((select (value #>> '{}')::timestamptz from platform_settings where key = 'claude_credito_lido_em'), now());
  v_proximo   date := coalesce((select (value #>> '{}')::date from platform_settings where key = 'claude_proximo_credito'), (current_date + 30));
  v_robos     jsonb := coalesce((select value from platform_settings where key = 'claude_robos'), '{}'::jsonb);
  v_hoje_lx   date := (now() at time zone 'Europe/Lisbon')::date;
  v_classe    text;
  v_cfg       record;
  v_gasto     numeric;
  v_gasto_dia numeric;
  v_gasto_jai numeric;
  v_resta     numeric;
  v_dias      int;
  v_auto      numeric;
  v_racao     numeric;
  v_pode      boolean;
  v_motivo    text;
  v_modelo    text;
  v_sem_saldo timestamptz;
  v_ultimo_ok timestamptz;
begin
  select classe into v_classe from ia_robos_regra where robo = p_robo;
  v_classe := coalesce(v_classe, case when p_prioridade <= 1 then 'pessoas' else 'interno' end);
  select * into v_cfg from ia_racao where id = 1;

  select coalesce(sum(custo_usd), 0) into v_gasto from ia_gastos where quando >= v_lido and modelo like 'claude-%';
  select coalesce(sum(custo_usd), 0) into v_gasto_dia from ia_gastos
   where (quando at time zone 'Europe/Lisbon')::date = v_hoje_lx and modelo like 'claude-%';
  select coalesce(sum(g.custo_usd), 0) into v_gasto_jai from ia_gastos g join ia_robos_regra r on r.classe = 'jai' and r.robo in (g.robo, g.perfil)
   where (g.quando at time zone 'Europe/Lisbon')::date = v_hoje_lx and g.modelo like 'claude-%';
  v_resta := v_credito - v_gasto;
  v_dias  := greatest(1, v_proximo - v_hoje_lx);
  v_auto  := greatest(0, v_resta + v_gasto_dia) / v_dias;
  v_racao := coalesce(v_cfg.racao_dia_usd, v_auto);

  v_modelo := coalesce(v_robos -> p_robo ->> 'modelo', case when v_classe = 'jai' then 'claude-opus-5-5'
                       when p_prioridade <= 2 then 'claude-sonnet-5-5' else 'claude-haiku-5-5' end);
  if v_modelo like 'claude-opus%' and v_classe <> 'jai' then v_modelo := 'claude-sonnet-5-5'; end if;

  select max(quando) into v_sem_saldo from ia_gastos
   where ok = false and quando > now() - interval '6 hours' and modelo like 'claude-%'
     and (erro ilike '%sem credito%' or erro ilike '%credit balance%' or erro ilike 'http 402%');
  select max(quando) into v_ultimo_ok from ia_gastos
   where ok = true and quando > now() - interval '6 hours' and modelo like 'claude-%';

  if coalesce((v_robos ->> 'ligado')::boolean, true) = false then
    v_pode := false; v_motivo := 'Claude desligado no painel';
  elsif public.ia_ultima_conversa_de_teste(p_robo) then
    v_pode := false; v_motivo := 'conta de teste: so motores gratis';
  elsif p_robo is not null and (v_robos -> p_robo) is not null and coalesce((v_robos -> p_robo ->> 'usar')::boolean, true) = false then
    v_pode := false; v_motivo := 'Claude desligado para este robo';
  elsif v_sem_saldo is not null and (v_ultimo_ok is null or v_ultimo_ok < v_sem_saldo) then
    v_pode := false;
    v_motivo := 'sem credito na API desde ' || to_char(v_sem_saldo at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ' (tenta outra vez 6 h depois)';
  elsif v_resta <= 0 then
    v_pode := false; v_motivo := 'saldo do Claude acabado: gratis so ate ao proximo credito';
  elsif v_classe = 'jai' then
    v_pode := v_gasto_jai < v_racao * (1 - v_cfg.reserva_clientes_pct / 100.0) and v_gasto_dia < v_racao;
    v_motivo := case when v_pode then 'Jai dentro da racao de hoje' else 'racao do Jai acabada hoje: espera pelo dia seguinte' end;
  elsif v_classe = 'interno' then
    -- 04/12/2026 (regra do Danilo): interno volta ao Claude; modelo do painel (Haiku por defeito);
    -- passada a racao do dia, desce ao Haiku em vez de ir aos gratis.
    v_pode := true;
    if v_gasto_dia >= v_racao and v_modelo not like 'claude-haiku%' then
      v_modelo := 'claude-haiku-5-5';
      v_motivo := 'interno: racao de hoje passada, desce ao Haiku (regra 04/12/2026)';
    else
      v_motivo := 'interno: Claude dentro da racao (regra 04/12/2026)';
    end if;
  else
    v_pode := true;
    v_motivo := case when v_gasto_dia < v_racao then 'pessoas: dentro da racao de hoje'
                     else 'pessoas: racao de hoje passada, mas clientes nunca ficam sem resposta' end;
  end if;

  return jsonb_build_object('pode', v_pode, 'motivo', v_motivo, 'modelo', v_modelo, 'classe', v_classe,
    'resta_usd', round(v_resta, 4), 'gasto_hoje_usd', round(v_gasto_dia, 4),
    'racao_hoje_usd', round(v_racao, 4), 'racao_automatica_usd', round(v_auto, 4),
    'parte_do_dia_usd', round(v_racao, 4), 'dias_ate_proximo', v_dias);
end;
$function$;

update public.ia_robos_regra set nota = coalesce(nota,'') || ' | 04/12: volta ao Claude (Haiku por defeito)', atualizado_em = now() where classe = 'interno';
