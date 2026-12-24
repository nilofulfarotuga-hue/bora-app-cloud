-- PROPOSTA (missão vigias-painel-2026-12-23, BLOCO 3 — PAINEL DE EMPRESA GRANDE: as três funções de leitura).
-- Quem aplica é a Claude.ai, fora das janelas 11:30-14:30 e 18:30-22:30 (Lisboa). Depende da b1 desta missão (casos).
--
-- admin_painel_hoje()               → Hoje: precisa de ti, pedidos ao vivo, estafetas ligados e lojas abertas, dinheiro de
--                                     hoje e da semana (os mesmos números de admin_dashboard_metrics_v2), casos abertos por
--                                     área, gráficos (pedidos por dia 30 d entregues/cancelados, receita por semana 12,
--                                     tempo médio de entrega por semana 12). Hora de Lisboa, sem demonstração.
-- admin_ficha_estafeta(p_user_id)   → entregas por semana, tempo médio, recusas, cancelamentos com motivo, avaliação, ganhos e
--                                     acertos (só leitura), documentos, casos ligados. <5 entregas no período = poucos_dados.
-- admin_ficha_loja(p_restaurant_id) → o mesmo para a loja (pedidos, vendas, aceitação, cancelamentos, acertos, documentos).
-- Só leitura, só admin. Nada de dinheiro se altera. Interruptor do ecrã: platform_settings feature_admin_painel_novo (nasce desligado).
-- Desfazer: drop function if exists public.admin_painel_hoje(), public.admin_ficha_estafeta(text), public.admin_ficha_loja(text);
--   delete from public.platform_settings where key = 'feature_admin_painel_novo';

set local lock_timeout = '2s';
set local statement_timeout = '30s';

insert into public.platform_settings (key, value, description, category)
values ('feature_admin_painel_novo', 'false'::jsonb, 'Painel de empresa grande (6 áreas, Hoje, fichas, casos). Desligado = painel de sempre. Nenhuma entrada se perde.', 'features')
on conflict (key) do nothing;

create or replace function public.admin_painel_hoje()
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v jsonb; m jsonb;
  v_agora timestamptz := now();
  v_dia_ini timestamptz := (date_trunc('day', now() at time zone 'Europe/Lisbon')) at time zone 'Europe/Lisbon';
  v_demo boolean := coalesce(public.admin_demo_visible(), false);
  v_fee integer := 50;  -- o mesmo recurso de admin_dashboard_metrics_v2 (taxa da Bora por marcação concluída)
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só para administradores' using errcode = '42501'; end if;
  m := public.admin_dashboard_metrics_v2();
  select jsonb_build_object(
    'lido_em', v_agora, 'versao', 1, 'modo_reserva', false,
    'hoje', m->'hoje', 'semana', m->'semana', 'dinheiro', m->'dinheiro', 'entregas', m->'entregas',
    'precisa_de_ti', jsonb_build_array(
       jsonb_build_object('chave', 'casos_p0', 'titulo', 'Casos P0 (dinheiro ou pedido em risco)', 'rota', '/admin/casos',
                          'quantos', (select count(*) from public.sentinela_casos where prioridade = 'P0' and estado not in ('fechado','ignorado'))),
       jsonb_build_object('chave', 'espera_danilo', 'titulo', 'Casos à tua espera (dinheiro)', 'rota', '/admin/casos',
                          'quantos', (select count(*) from public.sentinela_casos where espera_danilo and estado not in ('fechado','ignorado'))),
       jsonb_build_object('chave', 'acertos', 'titulo', 'Acertos da semana por pagar', 'rota', '/admin/acertos-semana',
                          'quantos', coalesce((m->'alertas'->>'acertos_pendentes')::int, 0)),
       jsonb_build_object('chave', 'presos', 'titulo', 'Pedidos presos sem estafeta', 'rota', '/admin/pedidos',
                          'quantos', coalesce((m->'alertas'->>'pedidos_presos_sem_estafeta')::int, 0)),
       jsonb_build_object('chave', 'marcacoes', 'titulo', 'Marcações por confirmar', 'rota', '/admin/marcacoes-por-confirmar',
                          'quantos', coalesce((m->'alertas'->>'marcacoes_por_confirmar')::int, 0)),
       jsonb_build_object('chave', 'retido', 'titulo', 'Dinheiro retido por falta', 'rota', '/admin/dinheiro-retido-falta',
                          'quantos', coalesce((m->'alertas'->>'dinheiro_retido_falta_n')::int, 0)),
       jsonb_build_object('chave', 'autorizacoes', 'titulo', 'Pedidos de autorização do Hermes', 'rota', '/admin/autorizacoes',
                          'quantos', (select count(*) from public.despacho where estado = 'a-espera-do-danilo')),
       jsonb_build_object('chave', 'aprovacoes_estafetas', 'titulo', 'Estafetas à espera de aprovação', 'rota', '/admin/estafetas',
                          'quantos', (select count(*) from public.drivers d where d.approval_status = 'pending' and d.deleted_at is null and not public.is_demo_driver(d.id::text)))),
    'pedidos_ao_vivo', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'status', o.status, 'tipo', o.order_type,
                          'minutos', floor(extract(epoch from v_agora - o.created_at) / 60)::int,
                          'loja', coalesce(o.vendor_name, (select r.name from public.restaurants r where r.id = o.restaurant_id)),
                          'estafeta', (select d.name from public.drivers d where d.user_id::text = o.assigned_driver_id))
                          order by o.created_at), '[]'::jsonb)
                        from public.orders o
                       where o.status in ('created','preparing','callingDriver','driverAccepted','pickedUp','onTheWay')
                         and o.created_at > v_agora - interval '12 hours' and (v_demo or not public.is_demo_order(o))),
    'agora', jsonb_build_object(
       'estafetas_ligados', (select count(*) from public.drivers d where d.is_online and d.last_heartbeat_at > v_agora - interval '5 minutes' and d.deleted_at is null and not public.is_demo_driver(d.id::text)),
       'lojas_abertas', (select count(*) from public.restaurants r where r.is_online and coalesce(r.coming_soon, false) = false and not public.is_demo_restaurant(r.id)),
       'lojas_parceiras', (select count(*) from public.restaurants r where r.is_partner and coalesce(r.coming_soon, false) = false and not public.is_demo_restaurant(r.id))),
    'casos_por_area', (select coalesce(jsonb_object_agg(area, n), '{}'::jsonb) from (select area, count(*) as n from public.sentinela_casos where estado not in ('fechado','ignorado') group by area) a),
    'graficos', jsonb_build_object(
       'pedidos_por_dia', (select coalesce(jsonb_agg(jsonb_build_object('dia', to_char(d.dia, 'YYYY-MM-DD'), 'entregues', coalesce(e.n, 0), 'cancelados', coalesce(c.n, 0)) order by d.dia), '[]'::jsonb)
                           from generate_series((v_dia_ini at time zone 'Europe/Lisbon')::date - 29, (v_dia_ini at time zone 'Europe/Lisbon')::date, interval '1 day') d(dia)
                           left join (select (coalesce(o.delivered_at, o.status_updated_at) at time zone 'Europe/Lisbon')::date as dia, count(*) as n from public.orders o
                                       where o.status = 'delivered' and coalesce(o.delivered_at, o.status_updated_at) >= v_dia_ini - interval '30 days' and (v_demo or not public.is_demo_order(o)) group by 1) e on e.dia = d.dia::date
                           left join (select (coalesce(o.cancelled_at, o.status_updated_at) at time zone 'Europe/Lisbon')::date as dia, count(*) as n from public.orders o
                                       where o.status in ('cancelled', 'rejected') and coalesce(o.cancelled_at, o.status_updated_at) >= v_dia_ini - interval '30 days' and (v_demo or not public.is_demo_order(o)) group by 1) c on c.dia = d.dia::date),
       'receita_por_semana', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(w.ini at time zone 'Europe/Lisbon', 'DD/MM'),
                                 'cents', coalesce((public._admin_receita_bora_cents(w.ini, w.ini + interval '7 days', v_demo, v_fee)->>'total_cents')::bigint, 0)) order by w.ini), '[]'::jsonb)
                              from (select (date_trunc('week', (v_dia_ini at time zone 'Europe/Lisbon')) - (n || ' weeks')::interval) at time zone 'Europe/Lisbon' as ini from generate_series(11, 0, -1) n) w),
       'tempo_por_semana', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(w.ini at time zone 'Europe/Lisbon', 'DD/MM'),
                                 'minutos', coalesce((select round(avg(extract(epoch from (o.delivered_at - o.created_at)) / 60)::numeric, 1) from public.orders o
                                                       where o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days'
                                                         and o.delivered_at > o.created_at and (v_demo or not public.is_demo_order(o))), 0),
                                 'entregas', (select count(*) from public.orders o where o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and (v_demo or not public.is_demo_order(o)))) order by w.ini), '[]'::jsonb)
                            from (select (date_trunc('week', (v_dia_ini at time zone 'Europe/Lisbon')) - (n || ' weeks')::interval) at time zone 'Europe/Lisbon' as ini from generate_series(11, 0, -1) n) w)))
  into v;
  -- o vigia do painel compara o número do painel com a conferência sempre que o Danilo abre o Hoje (precisa de sessão
  -- de admin; do relógio salta). Um erro aqui nunca estraga o Hoje.
  begin
    perform public._sentinela_det_vigia_painel();
  exception when others then
    null;
  end;
  return v;
end $$;
revoke all on function public.admin_painel_hoje() from public, anon;
grant execute on function public.admin_painel_hoje() to authenticated;

create or replace function public.admin_ficha_estafeta(p_user_id text)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v jsonb; d public.drivers%rowtype; v_demo boolean := coalesce(public.admin_demo_visible(), false);
  v_sem_ini timestamptz := (date_trunc('week', now() at time zone 'Europe/Lisbon') - interval '11 weeks') at time zone 'Europe/Lisbon';
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só para administradores' using errcode = '42501'; end if;
  select * into d from public.drivers where user_id::text = p_user_id or id::text = p_user_id limit 1;
  if not found then raise exception 'estafeta % não existe', p_user_id using errcode = 'P0002'; end if;
  select jsonb_build_object(
    'id', d.user_id, 'driver_id', d.id, 'nome', coalesce(d.name, d.email, d.user_id::text), 'tipo', 'estafeta',
    'subtitulo', concat_ws(' · ', d.vehicle_type, d.phone, case when d.is_online then 'ligado' else 'desligado' end, d.approval_status),
    'avaliacao', d.avg_rating, 'avaliacoes', coalesce(d.ratings_count, 0), 'periodo_semanas', 12,
    'semanas', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(w.ini at time zone 'Europe/Lisbon', 'DD/MM'),
                  'quantos', (select count(*) from public.orders o where o.assigned_driver_id = d.user_id::text and o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and (v_demo or not public.is_demo_order(o))),
                  'tempo_min', coalesce((select round(avg(extract(epoch from (o.delivered_at - coalesce(o.driver_assigned_at, o.created_at))) / 60)::numeric, 1) from public.orders o where o.assigned_driver_id = d.user_id::text and o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and o.delivered_at > coalesce(o.driver_assigned_at, o.created_at) and (v_demo or not public.is_demo_order(o))), 0),
                  'dinheiro_cents', coalesce((select round(sum(coalesce(o.driver_earnings, 0)) * 100) from public.orders o where o.assigned_driver_id = d.user_id::text and o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and (v_demo or not public.is_demo_order(o))), 0),
                  'cancelados', (select count(*) from public.orders o where o.assigned_driver_id = d.user_id::text and o.status = 'cancelled' and coalesce(o.cancelled_at, o.status_updated_at) >= w.ini and coalesce(o.cancelled_at, o.status_updated_at) < w.ini + interval '7 days'),
                  'recusas', (select count(*) from public.orders o where d.user_id::text = any(coalesce(o.tried_driver_ids, '{}')) and o.assigned_driver_id is distinct from d.user_id::text and o.created_at >= w.ini and o.created_at < w.ini + interval '7 days')
                ) order by w.ini), '[]'::jsonb)
                from (select v_sem_ini + (n || ' weeks')::interval as ini from generate_series(0, 11) n) w),
    'cancelamentos', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'quando', coalesce(o.cancelled_at, o.status_updated_at), 'motivo', coalesce(o.cancellation_reason, o.cancel_reason, o.cancellation_reason_code::text, 'sem motivo'), 'quem', o.cancellation_initiator) order by coalesce(o.cancelled_at, o.status_updated_at) desc), '[]'::jsonb)
                      from (select * from public.orders o where o.assigned_driver_id = d.user_id::text and o.status = 'cancelled' and o.created_at > now() - interval '90 days' order by coalesce(o.cancelled_at, o.status_updated_at) desc limit 20) o),
    'acertos', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(s.week_start_at at time zone 'Europe/Lisbon', 'DD/MM'), 'entregas', s.total_deliveries, 'ganhos_cents', round(coalesce(s.total_earnings, 0) * 100), 'saldo_cents', round(coalesce(s.net_balance, 0) * 100), 'direcao', s.direction, 'estado', s.status, 'pago_em', s.paid_at) order by s.week_start_at desc), '[]'::jsonb)
                from (select * from public.driver_weekly_settlements s where s.driver_id = d.id order by s.week_start_at desc limit 8) s),
    'documentos', jsonb_build_object('documento', d.document_photo_url is not null, 'selfie', d.registration_selfie_url is not null, 'veiculo', d.vehicle_doc_url is not null, 'iban', coalesce(d.iban, d.mbway_phone) is not null, 'nif', d.nif is not null, 'consentimento', d.consent_accepted_at is not null, 'estado', d.approval_status),
    'casos', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'prioridade', c.prioridade, 'titulo', c.titulo, 'estado', c.estado, 'ultima_vez', c.ultima_vez) order by c.ultima_vez desc), '[]'::jsonb)
              from public.sentinela_casos c where c.dados->>'user_id' = d.user_id::text or c.dados->>'driver_id' = d.id::text or c.dados->>'order_id' in (select o.id from public.orders o where o.assigned_driver_id = d.user_id::text and o.created_at > now() - interval '30 days')),
    'extra', jsonb_build_object('saldo_tokens', d.token_balance, 'divida_cents', d.debt_cents, 'bloqueado_divida', d.blocked_for_debt, 'banido', d.is_banned, 'ultimo_sinal', d.last_heartbeat_at, 'desde', d.created_at))
  into v;
  return v;
end $$;
revoke all on function public.admin_ficha_estafeta(text) from public, anon;
grant execute on function public.admin_ficha_estafeta(text) to authenticated;

create or replace function public.admin_ficha_loja(p_restaurant_id text)
returns jsonb language plpgsql stable security definer set search_path = public, pg_temp as $$
declare v jsonb; r public.restaurants%rowtype; v_demo boolean := coalesce(public.admin_demo_visible(), false);
  v_sem_ini timestamptz := (date_trunc('week', now() at time zone 'Europe/Lisbon') - interval '11 weeks') at time zone 'Europe/Lisbon';
begin
  if not coalesce(public.is_admin(), false) then raise exception 'só para administradores' using errcode = '42501'; end if;
  select * into r from public.restaurants where id = p_restaurant_id;
  if not found then raise exception 'loja % não existe', p_restaurant_id using errcode = 'P0002'; end if;
  select jsonb_build_object(
    'id', r.id, 'nome', r.name, 'tipo', 'loja',
    'subtitulo', concat_ws(' · ', r.category, case when r.is_partner then 'parceira' else 'não parceira' end, case when r.is_online then 'aberta' else 'fechada' end, r.phone),
    'avaliacao', r.avg_rating, 'avaliacoes', coalesce(r.ratings_count, 0), 'periodo_semanas', 12,
    'semanas', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(w.ini at time zone 'Europe/Lisbon', 'DD/MM'),
                  'quantos', (select count(*) from public.orders o where o.restaurant_id = r.id and o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and (v_demo or not public.is_demo_order(o))),
                  'tempo_min', coalesce((select round(avg(extract(epoch from (o.accepted_at - o.created_at)) / 60)::numeric, 1) from public.orders o where o.restaurant_id = r.id and o.accepted_at is not null and o.created_at >= w.ini and o.created_at < w.ini + interval '7 days' and o.accepted_at > o.created_at and (v_demo or not public.is_demo_order(o))), 0),
                  'dinheiro_cents', coalesce((select round(sum(coalesce(o.subtotal, 0)) * 100) from public.orders o where o.restaurant_id = r.id and o.status = 'delivered' and o.delivered_at >= w.ini and o.delivered_at < w.ini + interval '7 days' and (v_demo or not public.is_demo_order(o))), 0),
                  'cancelados', (select count(*) from public.orders o where o.restaurant_id = r.id and o.status in ('cancelled', 'rejected') and coalesce(o.cancelled_at, o.status_updated_at) >= w.ini and coalesce(o.cancelled_at, o.status_updated_at) < w.ini + interval '7 days'),
                  'recusas', (select count(*) from public.orders o where o.restaurant_id = r.id and o.status = 'rejected' and o.status_updated_at >= w.ini and o.status_updated_at < w.ini + interval '7 days')
                ) order by w.ini), '[]'::jsonb)
                from (select v_sem_ini + (n || ' weeks')::interval as ini from generate_series(0, 11) n) w),
    'cancelamentos', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'quando', coalesce(o.cancelled_at, o.status_updated_at), 'motivo', coalesce(o.cancellation_reason, o.cancel_reason, o.cancellation_reason_code::text, 'sem motivo'), 'quem', o.cancellation_initiator) order by coalesce(o.cancelled_at, o.status_updated_at) desc), '[]'::jsonb)
                      from (select * from public.orders o where o.restaurant_id = r.id and o.status in ('cancelled', 'rejected') and o.created_at > now() - interval '90 days' order by coalesce(o.cancelled_at, o.status_updated_at) desc limit 20) o),
    'acertos', (select coalesce(jsonb_agg(jsonb_build_object('semana', to_char(s.week_start_at at time zone 'Europe/Lisbon', 'DD/MM'), 'pedidos', s.total_orders, 'vendas_cents', round(coalesce(s.gross_sales, 0) * 100), 'saldo_cents', round(coalesce(s.net_balance, 0) * 100), 'direcao', s.direction, 'estado', s.status, 'pago_em', s.paid_at) order by s.week_start_at desc), '[]'::jsonb)
                from (select * from public.partner_weekly_settlements s where s.partner_id = r.id order by s.week_start_at desc limit 8) s),
    'documentos', jsonb_build_object('dono', r.owner_doc_url is not null, 'atividade', r.activity_doc_url is not null, 'iban', coalesce(r.iban, r.mbway_phone) is not null, 'nif', r.nif is not null, 'estado', r.approval_status, 'horario', r.business_hours is not null),
    'casos', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'prioridade', c.prioridade, 'titulo', c.titulo, 'estado', c.estado, 'ultima_vez', c.ultima_vez) order by c.ultima_vez desc), '[]'::jsonb)
              from public.sentinela_casos c where c.dados->>'restaurant_id' = r.id or c.dados->>'order_id' in (select o.id from public.orders o where o.restaurant_id = r.id and o.created_at > now() - interval '30 days')),
    'extra', jsonb_build_object('produtos_ativos', (select count(*) from public.products p where p.restaurant_id = r.id and coalesce(p.is_available, true)),
                                'produtos_sem_preco', (select count(*) from public.products p where p.restaurant_id = r.id and coalesce(p.is_available, true) and (p.price is null or p.price <= 0) and coalesce(p.sold_by_weight, false) = false),
                                'coming_soon', r.coming_soon, 'pausa_ate', r.pausa_ate, 'entrega_propria', r.entrega_propria, 'desde', r.created_at))
  into v;
  return v;
end $$;
revoke all on function public.admin_ficha_loja(text) from public, anon;
grant execute on function public.admin_ficha_loja(text) to authenticated;

-- PRONTO QUANDO: os números do Hoje são iguais aos do SELECT de conferência (prova em rollback no e2e_log) e as fichas
-- devolvem 12 semanas para um estafeta e uma loja reais.
