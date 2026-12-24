-- PROPOSTA (missão vigias-painel-2026-12-23, BLOCO 2 — UM VIGIA POR ÁREA). Quem aplica é a Claude.ai, fora das janelas
-- 11:30-14:30 e 18:30-22:30 (Lisboa). Depende da b1 desta missão (casos) e da PROPOSTA_20261223_predio_bora_b1 (andar/chefe).
--
-- Regras em SQL, sem IA. Aproveita as _sentinela_det_* que já existem (pedidos parados, pagamentos, erros repetidos, robôs,
-- carrinhos) e acrescenta só o que faltava, uma função por área. Cada vigia é um lugar no prédio (agentes_estado, andar 9,
-- departamento 'vigias'), com sinal pela última ronda (agentes_corridas) e a contagem de casos no resultado.
-- O que mexe: funções novas _sentinela_det_vigia_cliente / _vigia_estafeta / _vigia_loja / _vigia_casa / _vigia_painel e
-- _vigia_ronda; sentinela_varrer passa a correr também os vigias; linhas novas em agentes_estado (vigia-*, dono-do-painel).
-- Desfazer: repor sentinela_varrer sem os 5 nomes; drop function das 6 funções novas; delete das 6 linhas de agentes_estado
-- (ou fase='saiu', que é o que o prédio prefere).

set local lock_timeout = '2s';
set local statement_timeout = '30s';

-- 0. Registo da ronda de um vigia (sinal do prédio): uma corrida por ronda, com o que encontrou.
create or replace function public._vigia_ronda(p_vigia text, p_ini timestamptz, p_casos integer, p_nota text)
returns void language sql security definer set search_path = public, pg_temp as $$
  insert into public.agentes_corridas (agente, origem, quando, ok, ms, resultado, pedido)
  values (p_vigia, 'vigia', now(), true, (extract(epoch from clock_timestamp() - p_ini) * 1000)::int,
          p_casos || ' caso(s) novo(s). ' || coalesce(p_nota, ''), 'ronda');
$$;

-- 1. CLIENTE: morada não encontrada; app que fecha sozinha; pagamento falhado seguido de desistência.
create or replace function public._sentinela_det_vigia_cliente()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_ini timestamptz := clock_timestamp();
begin
  -- (a) morada não encontrada: 3+ falhas no mesmo ecrã em 60 min (web_health_events)
  for r in
    select coalesce(ecra, '?') as ecra, motivo, count(*) as c, count(distinct user_id) as pessoas
      from public.web_health_events
     where criado_em > now() - interval '60 minutes' and motivo in ('geocode_manual_falhou', 'sem_resultados')
     group by 1, 2 having count(*) >= 3
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:cliente:morada:' || r.motivo || ':' || r.ecra,
         'Clientes não conseguem achar a morada (' || r.ecra || ', ' || r.c || ' vezes em 60 min)',
         jsonb_build_object('area', 'cliente', 'prioridade', case when r.pessoas >= 3 then 'P1' else 'P2' end,
                            'assinatura', 'cliente:morada:' || r.motivo || ':' || r.ecra, 'vezes', r.c, 'pessoas', r.pessoas, 'origem', 'web_health_events'), 60) is not null
    then n := n + 1; end if;
  end loop;
  -- (b) app que fecha sozinha: já a apanha _sentinela_det_erros (debug_crash_logs saida_app). Aqui só quando é a mesma
  --     pessoa 3+ vezes numa hora (alguém que não consegue usar a app).
  for r in
    select user_id, count(*) as c, (array_agg(error_message order by created_at desc))[1] as amostra
      from public.debug_crash_logs
     where created_at > now() - interval '60 minutes' and screen = 'saida_app' and user_id is not null
     group by user_id having count(*) >= 3
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:cliente:fecha:' || r.user_id,
         'A app fecha sozinha a um cliente (' || r.c || ' vezes em 60 min)',
         jsonb_build_object('area', 'cliente', 'prioridade', 'P1', 'assinatura', 'cliente:app-fecha-mesma-pessoa', 'user_id', r.user_id,
                            'vezes', r.c, 'amostra', left(r.amostra, 200), 'origem', 'debug_crash_logs'), 120) is not null
    then n := n + 1; end if;
  end loop;
  -- (c) pagamento falhou e o cliente desistiu: falha há 30-120 min e nenhum pedido dessa pessoa desde então
  for r in
    select f.user_id, f.vertical, f.stage, max(f.created_at) as quando, count(*) as c
      from public.payment_client_failures f
     where f.created_at between now() - interval '120 minutes' and now() - interval '30 minutes'
       and f.user_id is not null
       and not exists (select 1 from public.orders o where o.user_id = f.user_id and o.created_at > f.created_at
                        and coalesce(o.is_test_order, false) = false and o.payment_status in ('paid', 'succeeded', 'authorized'))
     group by f.user_id, f.vertical, f.stage
  loop
    if public.sentinela_registar('vigia', 'urgente', 'vigia:cliente:pagamento:' || r.user_id || ':' || to_char(r.quando, 'YYYYMMDDHH24'),
         'Pagamento falhou e o cliente desistiu (' || coalesce(r.vertical, '?') || ', ' || coalesce(r.stage, '?') || ')',
         jsonb_build_object('area', 'cliente', 'prioridade', 'P1', 'assinatura', 'cliente:pagamento-falhou-desistiu:' || coalesce(r.stage, '?'),
                            'user_id', r.user_id, 'vezes', r.c, 'origem', 'payment_client_failures'), 240) is not null
    then n := n + 1; end if;
  end loop;
  perform public._vigia_ronda('vigia-cliente', v_ini, n, 'morada, app que fecha, pagamento falhado');
  return n;
end $$;

-- 2. ESTAFETA: chamada sem resposta; talão que não bate; app que fecha durante uma entrega.
create or replace function public._sentinela_det_vigia_estafeta()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_ini timestamptz := clock_timestamp();
begin
  -- (a) chamada sem resposta: pedido a chamar há 10+ min, 3+ estafetas tentados, ninguém aceitou
  for r in
    select o.id, coalesce(array_length(o.tried_driver_ids, 1), 0) as tentados,
           floor(extract(epoch from now() - coalesce(o.dispatch_calling_since, o.status_updated_at)) / 60)::int as min
      from public.orders o
     where o.status = 'callingDriver' and o.assigned_driver_id is null
       and coalesce(o.is_test_order, false) = false and o.created_at > now() - interval '12 hours'
       and coalesce(array_length(o.tried_driver_ids, 1), 0) >= 3
       and coalesce(o.dispatch_calling_since, o.status_updated_at) < now() - interval '10 minutes'
  loop
    if public.sentinela_registar('vigia', 'urgente', 'vigia:estafeta:semresposta:' || r.id,
         'Estafetas não respondem à chamada (' || r.tentados || ' tentados, ' || r.min || ' min)',
         jsonb_build_object('area', 'estafeta', 'prioridade', 'P1', 'assinatura', 'estafeta:chamada-sem-resposta:' || r.id,
                            'order_id', r.id, 'tentados', r.tentados, 'minutos', r.min, 'origem', 'orders'), 240) is not null
    then n := n + 1; end if;
  end loop;
  -- (b) talão que não bate com o pedido (order_lifecycle_errors talao.conferencia)
  for r in
    select e.order_id, max(e.occurred_at) as quando, count(*) as c, (array_agg(e.error_message order by e.occurred_at desc))[1] as msg
      from public.order_lifecycle_errors e
     where e.component = 'talao.conferencia' and e.occurred_at > now() - interval '60 minutes'
     group by e.order_id
  loop
    if public.sentinela_registar('vigia', 'urgente', 'vigia:estafeta:talao:' || coalesce(r.order_id, '?'),
         'Talão não bate com o pedido',
         jsonb_build_object('area', 'estafeta', 'prioridade', 'P1', 'assinatura', 'estafeta:talao-nao-bate:' || coalesce(r.order_id, '?'),
                            'order_id', r.order_id, 'vezes', r.c, 'amostra', left(r.msg, 200), 'origem', 'order_lifecycle_errors'), 240) is not null
    then n := n + 1; end if;
  end loop;
  -- (c) app fechou durante uma entrega (o fecho é de um estafeta com pedido na rua)
  for r in
    select d.user_id, o.id as order_id, count(*) as c
      from public.debug_crash_logs l
      join public.drivers d on d.user_id = l.user_id
      join public.orders o on o.assigned_driver_id = d.user_id::text and o.status in ('driverAccepted', 'pickedUp', 'onTheWay')
     where l.created_at > now() - interval '30 minutes' and l.screen = 'saida_app'
       and coalesce(o.is_test_order, false) = false
     group by d.user_id, o.id
  loop
    if public.sentinela_registar('vigia', 'urgente', 'vigia:estafeta:fechou:' || r.order_id,
         'A app do estafeta fechou durante uma entrega (' || r.c || ' vez(es))',
         jsonb_build_object('area', 'estafeta', 'prioridade', 'P1', 'assinatura', 'estafeta:app-fechou-na-entrega:' || r.order_id,
                            'order_id', r.order_id, 'user_id', r.user_id, 'vezes', r.c, 'origem', 'debug_crash_logs'), 60) is not null
    then n := n + 1; end if;
  end loop;
  perform public._vigia_ronda('vigia-estafeta', v_ini, n, 'chamada sem resposta, talão, app na entrega');
  return n;
end $$;

-- 3. LOJA: pedido por aceitar (já em _sentinela_det_pedidos); loja aberta sem produtos ou sem preço.
create or replace function public._sentinela_det_vigia_loja()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_ini timestamptz := clock_timestamp();
begin
  for r in
    select rt.id, rt.name,
           (select count(*) from public.products p where p.restaurant_id = rt.id and coalesce(p.is_available, true)) as ativos,
           (select count(*) from public.products p where p.restaurant_id = rt.id and coalesce(p.is_available, true)
              and (p.price is null or p.price <= 0) and coalesce(p.sold_by_weight, false) = false and coalesce(p.variable_weight, false) = false) as sem_preco
      from public.restaurants rt
     where rt.is_online = true and coalesce(rt.coming_soon, false) = false and coalesce(rt.is_active_admin, true)
       and coalesce(rt.approval_status, 'approved') = 'approved'
       and not public.is_demo_restaurant(rt.id)
  loop
    if r.ativos = 0 then
      if public.sentinela_registar('vigia', 'normal', 'vigia:loja:semprodutos:' || r.id,
           'Loja aberta sem produtos: ' || r.name,
           jsonb_build_object('area', 'loja', 'prioridade', 'P2', 'assinatura', 'loja:aberta-sem-produtos:' || r.id,
                              'restaurant_id', r.id, 'loja', r.name, 'origem', 'products'), 720) is not null
      then n := n + 1; end if;
    elsif r.sem_preco > 0 then
      if public.sentinela_registar('vigia', 'normal', 'vigia:loja:sempreco:' || r.id,
           'Loja aberta com ' || r.sem_preco || ' produto(s) sem preço: ' || r.name,
           jsonb_build_object('area', 'loja', 'prioridade', 'P2', 'assinatura', 'loja:produtos-sem-preco:' || r.id,
                              'restaurant_id', r.id, 'loja', r.name, 'sem_preco', r.sem_preco, 'origem', 'products'), 720) is not null
      then n := n + 1; end if;
    end if;
  end loop;
  perform public._vigia_ronda('vigia-loja', v_ini, n, 'loja aberta sem produtos ou sem preço (pedido por aceitar: vigia dos pedidos)');
  return n;
end $$;

-- 4. CASA & MANUTENÇÃO (limpeza, lavagem, montagem): pedido sem resposta; trabalho que passou da hora; avaliação ou
--    garantia por tratar.
create or replace function public._sentinela_det_vigia_casa()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_ini timestamptz := clock_timestamp();
  v_espera numeric := public._sentinela_num('sentinela_min_limpeza_espera', 30);
begin
  -- (a) pedido sem resposta
  for r in
    select 'limpeza' as area, b.id::text as ref, floor(extract(epoch from now() - b.created_at) / 60)::int as min
      from public.cleaning_bookings b
     where b.cleaner_id is null and b.cancelled_at is null and b.completed_at is null and coalesce(b.is_test_order, false) = false
       and b.status not like 'cancelled%' and b.created_at < now() - make_interval(mins => v_espera::int) and b.created_at > now() - interval '3 days'
    union all
    select 'limpeza', w.id::text, floor(extract(epoch from now() - w.created_at) / 60)::int
      from public.carwash_bookings w
     where w.washer_id is null and w.cancelled_at is null and w.completed_at is null and coalesce(w.is_test_order, false) = false
       and w.status not like 'cancelled%' and w.created_at < now() - make_interval(mins => v_espera::int) and w.created_at > now() - interval '3 days'
    union all
    select 'montagem', c.id::text, floor(extract(epoch from now() - c.created_at) / 60)::int
      from public.casa_pedidos c
     where c.profissional_id is null and c.accepted_at is null and c.cancelled_at is null and coalesce(c.is_test_order, false) = false
       and c.estado not in ('cancelado', 'concluido') and c.created_at < now() - make_interval(mins => v_espera::int) and c.created_at > now() - interval '3 days'
  loop
    if public.sentinela_registar('vigia', 'urgente', 'vigia:casa:semresposta:' || r.ref,
         'Pedido de ' || r.area || ' sem resposta há ' || r.min || ' min',
         jsonb_build_object('area', r.area, 'prioridade', 'P1', 'assinatura', r.area || ':pedido-sem-resposta:' || r.ref, 'ref', r.ref, 'minutos', r.min), 240) is not null
    then n := n + 1; end if;
  end loop;
  -- (b) trabalho que passou da hora (marcado, não concluído, hora + duração já passou há 30+ min)
  for r in
    select 'limpeza' as area, b.id::text as ref, b.scheduled_at from public.cleaning_bookings b
     where b.cleaner_id is not null and b.completed_at is null and b.done_at is null and b.cancelled_at is null and coalesce(b.is_test_order, false) = false
       and b.scheduled_at + make_interval(mins => coalesce(b.duration_min, 120)) < now() - interval '30 minutes' and b.scheduled_at > now() - interval '3 days'
    union all
    select 'limpeza', w.id::text, w.scheduled_at from public.carwash_bookings w
     where w.washer_id is not null and w.completed_at is null and w.done_at is null and w.cancelled_at is null and coalesce(w.is_test_order, false) = false
       and coalesce(w.scheduled_at, w.created_at) + make_interval(mins => coalesce(w.duration_min, 90)) < now() - interval '30 minutes' and w.created_at > now() - interval '3 days'
    union all
    select 'montagem', c.id::text, c.scheduled_at from public.casa_pedidos c
     where c.profissional_id is not null and c.done_at is null and c.cancelled_at is null and coalesce(c.is_test_order, false) = false
       and c.scheduled_at + make_interval(mins => coalesce(c.duracao_min, 120)) < now() - interval '30 minutes' and c.scheduled_at > now() - interval '3 days'
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:casa:atrasado:' || r.ref,
         'Trabalho de ' || r.area || ' passou da hora (' || to_char(r.scheduled_at at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') || ')',
         jsonb_build_object('area', r.area, 'prioridade', 'P2', 'assinatura', r.area || ':passou-da-hora:' || r.ref, 'ref', r.ref), 240) is not null
    then n := n + 1; end if;
  end loop;
  -- (c) garantia ou avaliação por tratar
  for r in
    select g.id::text as ref, g.motivo from public.cleaning_garantias g
     where g.estado not in ('fechada', 'resolvida', 'recusada') and g.admin_alertado_em is null and g.created_at > now() - interval '14 days'
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:casa:garantia:' || r.ref, 'Garantia de limpeza por tratar',
         jsonb_build_object('area', 'limpeza', 'prioridade', 'P2', 'assinatura', 'limpeza:garantia-por-tratar:' || r.ref, 'ref', r.ref, 'motivo', left(r.motivo, 200)), 1440) is not null
    then n := n + 1; end if;
  end loop;
  for r in
    select c.id::text as ref, c.rating_cliente, c.comentario_cliente from public.casa_pedidos c
     where c.rating_cliente is not null and c.rating_cliente <= 2 and c.done_at > now() - interval '7 days' and c.refazer_pedido_em is null
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:casa:avaliacao:' || r.ref, 'Avaliação baixa num trabalho de casa (' || r.rating_cliente || ' estrelas)',
         jsonb_build_object('area', 'montagem', 'prioridade', 'P2', 'assinatura', 'montagem:avaliacao-baixa:' || r.ref, 'ref', r.ref, 'comentario', left(r.comentario_cliente, 200)), 1440) is not null
    then n := n + 1; end if;
  end loop;
  perform public._vigia_ronda('vigia-casa', v_ini, n, 'sem resposta, passou da hora, garantia e avaliação');
  return n;
end $$;

-- 5. PAINEL: chamada do painel que deu erro; número do painel diferente do SELECT de conferência.
create or replace function public._sentinela_det_vigia_painel()
returns integer language plpgsql security definer set search_path = public, pg_temp as $$
declare r record; n integer := 0; v_ini timestamptz := clock_timestamp();
  v_metrics jsonb; v_painel integer; v_conferencia integer; v_dia_ini timestamptz;
begin
  -- (a) erros do painel web (fechos da app na web em rotas /admin)
  for r in
    select coalesce(route, '?') as rota, public._sentinela_limpa(error_message) as amostra, count(*) as c
      from public.debug_crash_logs
     where created_at > now() - interval '60 minutes' and platform = 'web' and coalesce(route, '') like '%admin%'
     group by 1, 2 having count(*) >= 2
  loop
    if public.sentinela_registar('vigia', 'normal', 'vigia:painel:erro:' || md5(r.rota || r.amostra),
         'Chamada do painel deu erro (' || r.rota || ', ' || r.c || ' vezes em 60 min)',
         jsonb_build_object('area', 'painel', 'prioridade', 'P2', 'assinatura', 'painel:erro:' || r.rota, 'rota', r.rota, 'amostra', r.amostra, 'vezes', r.c, 'origem', 'debug_crash_logs'), 120) is not null
    then n := n + 1; end if;
  end loop;
  -- (b) número do painel ≠ SELECT de conferência (entregues hoje, hora de Lisboa, sem demonstração).
  --     Só com sessão de admin (a função do painel exige-a): corre quando o Danilo abre o Hoje (admin_painel_hoje chama
  --     este vigia); do relógio, sem sessão, salta sem alarme falso.
  if coalesce(public.is_admin(), false) then
  begin
    v_metrics := public.admin_dashboard_metrics_v2();
    v_painel := coalesce((v_metrics->'entregas'->>'entregues_hoje')::int, -1);
    v_dia_ini := (date_trunc('day', now() at time zone 'Europe/Lisbon')) at time zone 'Europe/Lisbon';
    select count(*) into v_conferencia from public.orders o
     where o.status = 'delivered' and coalesce(o.delivered_at, o.status_updated_at) >= v_dia_ini
       and (public.admin_demo_visible() or not public.is_demo_order(o));
    if v_painel <> v_conferencia then
      if public.sentinela_registar('vigia', 'urgente', 'vigia:painel:numero:entregues_hoje:' || to_char(now(), 'YYYYMMDDHH24'),
           'Número do painel não bate: entregues hoje ' || v_painel || ' no painel, ' || v_conferencia || ' na conferência',
           jsonb_build_object('area', 'painel', 'prioridade', 'P1', 'assinatura', 'painel:numero-nao-bate:entregues_hoje', 'painel', v_painel, 'conferencia', v_conferencia), 60) is not null
      then n := n + 1; end if;
    end if;
  exception when others then
    if public.sentinela_registar('vigia', 'urgente', 'vigia:painel:rpc:' || to_char(now(), 'YYYYMMDDHH24'),
         'A função dos números do painel falhou: ' || left(sqlerrm, 120),
         jsonb_build_object('area', 'painel', 'prioridade', 'P1', 'assinatura', 'painel:rpc-falhou', 'erro', left(sqlerrm, 300)), 60) is not null
    then n := n + 1; end if;
  end;
  end if;
  perform public._vigia_ronda('vigia-painel', v_ini, n, 'erros do painel web, número do painel vs conferência');
  return n;
end $$;

revoke all on function public._sentinela_det_vigia_cliente() from public, anon, authenticated;
revoke all on function public._sentinela_det_vigia_estafeta() from public, anon, authenticated;
revoke all on function public._sentinela_det_vigia_loja() from public, anon, authenticated;
revoke all on function public._sentinela_det_vigia_casa() from public, anon, authenticated;
revoke all on function public._sentinela_det_vigia_painel() from public, anon, authenticated;
revoke all on function public._vigia_ronda(text,timestamptz,integer,text) from public, anon, authenticated;

-- 6. sentinela_varrer corre também os vigias (a lista era pedidos, servicos, pagamentos, erros, robos, carrinhos).
create or replace function public.sentinela_varrer()
returns jsonb language plpgsql security definer set search_path = public, pg_temp set statement_timeout = '25s' as $$
declare
  v_ini timestamptz := clock_timestamp();
  v_ligada boolean;
  v_nome text; v_n integer; v_total integer := 0; v_erros integer := 0; v_msg text := null;
  v_res jsonb := '{}'::jsonb;
begin
  if not pg_try_advisory_xact_lock(hashtext('sentinela_varrer')) then
    return jsonb_build_object('ocupada', true);
  end if;
  select coalesce((value #>> '{}')::boolean, true) into v_ligada from public.platform_settings where key = 'sentinela_ligada';
  v_ligada := coalesce(v_ligada, true);
  if not v_ligada then
    update public.sentinela_estado set ultima_varredura = now(), duracao_ms = 0, eventos_novos = 0, detetores_com_erro = 0, ligada = false where id = 1;
    return jsonb_build_object('ligada', false);
  end if;
  foreach v_nome in array array['pedidos', 'servicos', 'pagamentos', 'erros', 'robos', 'carrinhos',
                                'vigia_cliente', 'vigia_estafeta', 'vigia_loja', 'vigia_casa', 'vigia_painel'] loop
    begin
      execute format('select public.%I()', '_sentinela_det_' || v_nome) into v_n;
      v_res := v_res || jsonb_build_object(v_nome, coalesce(v_n, 0));
      v_total := v_total + coalesce(v_n, 0);
    exception when others or query_canceled then
      v_erros := v_erros + 1;
      v_msg := coalesce(v_msg || ' | ', '') || v_nome || ': ' || left(sqlerrm, 200);
      v_res := v_res || jsonb_build_object(v_nome, 'erro');
    end;
  end loop;
  update public.sentinela_estado
     set ultima_varredura = now(),
         duracao_ms = (extract(epoch from clock_timestamp() - v_ini) * 1000)::int,
         eventos_novos = v_total, detetores_com_erro = v_erros,
         ultimo_erro = coalesce(v_msg, ultimo_erro),
         ultimo_erro_em = case when v_msg is not null then now() else ultimo_erro_em end,
         ligada = true
   where id = 1;
  return jsonb_build_object('ligada', true, 'eventos_novos', v_total, 'detetores_com_erro', v_erros, 'por_detetor', v_res);
end $$;

-- 7. Os vigias e o dono do painel são lugares no prédio (andar 9, Auditoria e segurança; chefe: fiscal).
insert into public.agentes_estado (agente, ligado, papel, departamento, computador, teto_dia_eur, arquivado, fonte_sinal, sinal_chave, fase, nome_visivel, nota_sinal, andar, chefe)
values
  ('vigia-cliente',  true, 'Vigia da área do cliente: morada, app que fecha, pagamento falhado', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Vigia dos Clientes', 'Regras em SQL, sem IA; corre com a sentinela (1 min)', 9, 'fiscal'),
  ('vigia-estafeta', true, 'Vigia da área do estafeta: chamada sem resposta, talão, app na entrega', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Vigia dos Estafetas', 'Regras em SQL, sem IA; corre com a sentinela (1 min)', 9, 'fiscal'),
  ('vigia-loja',     true, 'Vigia da área da loja: pedido por aceitar, loja aberta sem produtos ou sem preço', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Vigia das Lojas', 'Regras em SQL, sem IA; corre com a sentinela (1 min)', 9, 'fiscal'),
  ('vigia-casa',     true, 'Vigia de limpeza, lavagem e montagem: sem resposta, passou da hora, garantia, avaliação', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Vigia da Casa', 'Regras em SQL, sem IA; corre com a sentinela (1 min)', 9, 'fiscal'),
  ('vigia-painel',   true, 'Vigia do painel: chamada que deu erro, número diferente da conferência', 'vigias', null, 0, false, 'corridas', null, 'contratado', 'Vigia do Painel', 'Regras em SQL, sem IA; corre com a sentinela (1 min)', 9, 'fiscal'),
  ('dono-do-painel', true, 'Dono do painel: responde no canto do painel, abre o ecrã pedido e cria tarefas', 'vigias', null, 0, false, 'e2e_log', '^painel-robo-conversa', 'contratado', 'Dono do Painel', 'Sinal pelas conversas do painel (e2e_log)', 9, 'claude-ai')
on conflict (agente) do update
   set papel = excluded.papel, departamento = excluded.departamento, nome_visivel = excluded.nome_visivel,
       nota_sinal = excluded.nota_sinal, andar = excluded.andar, chefe = excluded.chefe, fonte_sinal = excluded.fonte_sinal,
       sinal_chave = excluded.sinal_chave, arquivado = false, fase = case when public.agentes_estado.fase = 'saiu' then 'contratado' else public.agentes_estado.fase end;

-- PRONTO QUANDO: cada vigia correu uma ronda em rollback, com o que encontrou nos últimos 7 dias escrito no e2e_log.
