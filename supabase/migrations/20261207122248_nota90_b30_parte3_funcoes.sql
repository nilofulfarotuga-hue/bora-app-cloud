-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b30_parte3_funcoes.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA · nota-90 · B30 "Levantar já" · PARTE 3 de 3: as funções
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO. NÃO APLICADA. Autorização do Danilo: 05/12/2026 10:02
-- ("Eu autorizo fazer o que mexe com o dinheiro aí"). Nasce DESLIGADO
-- (feature_levantar_ja = false: o servidor recusa tudo e a app não mostra o botão).
-- Precisa das partes 1 e 2.
--
-- AS REGRAS (prompt da missão, B30)
--   - O estafeta pede o saldo JÁ GANHO: o líquido da semana em curso (entregas feitas,
--     descontado o dinheiro que tem em mão), tal e qual o acerto semanal o calcula
--     (compute_driver_settlement), menos o que já levantou esta semana e menos acertos
--     antigos em que ainda deve à Bora.
--   - Mínimo 10 € (levantar_ja_minimo_cents), sem taxa, uma vez por dia (hora de Lisboa).
--   - Pela Stripe Connect se tiver conta ligada com pagamentos ativos E
--     levantar_ja_stripe_ligado = true; senão vai para a fila do painel com prazo de 24 h
--     (levantar_ja_prazo_horas) e o admin fecha com comprovativo.
--   - Usa a tabela payouts (linha 'pending') emparelhada com a linha NEGATIVA no ledger
--     (tipo 'payout', referência 'payout:<id do payout>', igual à create_payout de sempre).
--   - O acerto semanal desconta o que já foi levantado (parte 2).
--   - Recusar (só da fila, só enquanto o acerto da semana não foi pago): estorno no ledger
--     (+valor, 'payout_estorno:<id>'), payout 'failed', e o valor volta ao acerto.
--
-- O QUE ESCREVE: payouts (insert; status pending→paid/failed), ledger_entries (só insert:
-- -valor ao pedir, +valor ao recusar), levantamentos_ja, admin_notifications, admin_audit_log.
-- NÃO TOCA em: orders, drivers, carteiras, bora_tokens, preços, taxas, comissões, ganhos por
-- pedido, post_order_to_ledger, apply_order_financial_split, dispatch, stripe-webhook.
--
-- SEM DROP. Os REVOKE são só das funções NOVAS deste ficheiro (no Supabase nascem abertas).
-- Idempotente (CREATE OR REPLACE).
--
-- COMO SE REVERTE
--   Parar já: update public.platform_settings set value = 'false'::jsonb where key = 'feature_levantar_ja';
--   Desfazer: docs/propostas/nota-90-2026-12-05/b30/REVERTER_b30.sql
-- =============================================================================

-- ── Ajudantes (internos: ninguém de fora os chama) ──────────────────────────────
create or replace function public._levantar_ja_bool(p_key text)
returns boolean
language plpgsql stable security definer set search_path to 'public'
as $$
declare v jsonb;
begin
  select value into v from public.platform_settings where key = p_key;
  if v is null then return false; end if;
  if jsonb_typeof(v) = 'boolean' then return (v #>> '{}')::boolean; end if;
  return lower(coalesce(v #>> '{}', '')) in ('true', '1', 'sim', 'on');
exception when others then
  return false;
end $$;

create or replace function public._levantar_ja_int(p_key text, p_def integer, p_min integer, p_max integer)
returns integer
language plpgsql stable security definer set search_path to 'public'
as $$
declare v integer;
begin
  select round((value #>> '{}')::numeric)::integer into v
    from public.platform_settings where key = p_key;
  if v is null then return p_def; end if;
  return least(greatest(v, p_min), p_max);
exception when others then
  return p_def;
end $$;

-- As contas do "Levantar já" de um estafeta (user_id), sempre a partir do acerto oficial.
create or replace function public._levantar_ja_contas(p_driver uuid)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_calc    jsonb;
  v_dividas numeric := 0;
  v_liquido numeric;
begin
  v_calc := public.compute_driver_settlement(p_driver, now(), false);
  if not (v_calc ? 'levantado_ja') then
    raise exception 'b30_parte2_por_aplicar' using errcode = 'P0001';
  end if;
  -- Acertos de semanas anteriores ainda por fechar em que o estafeta deve à Bora.
  select coalesce(sum(-s.net_balance), 0) into v_dividas
    from public.driver_weekly_settlements s
   where s.driver_id = p_driver
     and s.status = 'pending'
     and s.net_balance < 0
     and s.week_start_at < (v_calc ->> 'week_start')::timestamptz;
  v_liquido := (v_calc ->> 'net_balance')::numeric;  -- já sem o levantado desta semana (parte 2)
  return jsonb_build_object(
    'semana_inicio',            v_calc -> 'week_start',
    'semana_fim',               v_calc -> 'week_end',
    'entregas',                 (v_calc ->> 'total_deliveries')::integer,
    'ganho_cents',              round((v_calc ->> 'total_earnings')::numeric * 100)::integer,
    'dinheiro_em_mao_cents',    round((v_calc ->> 'total_cash_received')::numeric * 100)::integer,
    'reembolsos_cents',         round((v_calc ->> 'total_reimbursements')::numeric * 100)::integer,
    'tokens_convertidos_cents', round((v_calc ->> 'tokens_converted_value')::numeric * 100)::integer,
    'levantado_semana_cents',   round((v_calc ->> 'levantado_ja')::numeric * 100)::integer,
    'liquido_semana_cents',     round(v_liquido * 100)::integer,
    'dividas_antigas_cents',    round(v_dividas * 100)::integer,
    'disponivel_cents',         greatest(0, floor((v_liquido - v_dividas) * 100))::integer
  );
end $$;

-- Por onde vai o dinheiro: 'stripe' (transferência Connect) ou 'fila' (o admin paga).
create or replace function public._levantar_ja_via(p_driver uuid)
returns text
language plpgsql stable security definer set search_path to 'public'
as $$
declare v_conta text; v_pagamentos boolean;
begin
  if not public._levantar_ja_bool('levantar_ja_stripe_ligado')
     or not public._levantar_ja_bool('stripe_connect_enabled') then
    return 'fila';
  end if;
  select nullif(trim(d.stripe_account_id), ''), coalesce(d.stripe_payouts_enabled, false)
    into v_conta, v_pagamentos
    from public.drivers d where d.user_id = p_driver;
  return case when v_conta is not null and v_pagamentos then 'stripe' else 'fila' end;
end $$;

-- Porque é que o estafeta não pode levantar agora (null = pode).
create or replace function public._levantar_ja_bloqueio(p_driver uuid, p_contas jsonb)
returns text
language plpgsql stable security definer set search_path to 'public'
as $$
declare
  d   record;
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_min integer := public._levantar_ja_int('levantar_ja_minimo_cents', 1000, 100, 100000);
begin
  if not public._levantar_ja_bool('feature_levantar_ja') then return 'desligado'; end if;
  select approval_status, is_banned, deleted_at, blocked_for_debt into d
    from public.drivers where user_id = p_driver;
  if not found then return 'nao_e_estafeta'; end if;
  if coalesce(d.approval_status, '') <> 'approved' then return 'conta_nao_aprovada'; end if;
  if coalesce(d.is_banned, false) or d.deleted_at is not null then return 'conta_bloqueada'; end if;
  if coalesce(d.blocked_for_debt, false) then return 'bloqueado_por_divida'; end if;
  if exists (select 1 from public.levantamentos_ja l
              where l.driver_id = p_driver and l.dia_lisboa = v_hoje and l.estado <> 'recusado') then
    return 'ja_levantou_hoje';
  end if;
  if exists (select 1 from public.driver_weekly_settlements s
              where s.driver_id = p_driver
                and s.week_start_at = (p_contas ->> 'semana_inicio')::timestamptz
                and s.status in ('paid', 'received')) then
    return 'semana_fechada';
  end if;
  if coalesce((p_contas ->> 'disponivel_cents')::integer, 0) < v_min then
    return 'abaixo_do_minimo';
  end if;
  return null;
end $$;

create or replace function public._levantar_ja_linha(l public.levantamentos_ja)
returns jsonb
language sql stable security definer set search_path to 'public'
as $$
  select jsonb_build_object(
    'id', l.id, 'valor_cents', l.valor_cents, 'estado', l.estado, 'via', l.via,
    'dia', l.dia_lisboa, 'criado_em', l.criado_em, 'prazo_ate', l.prazo_ate,
    'pago_em', l.pago_em, 'metodo', l.metodo, 'motivo', l.motivo)
$$;

-- ── Estafeta ─────────────────────────────────────────────────────────────────
-- O cartão "Levantar já" do ecrã Ganhos.
create or replace function public.levantar_ja_saldo()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_uid    uuid := auth.uid();
  v_contas jsonb;
  v_ult    jsonb;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  if not exists (select 1 from public.drivers where user_id = v_uid) then
    return jsonb_build_object('ok', false, 'erro', 'nao_e_estafeta');
  end if;
  if not public._levantar_ja_bool('feature_levantar_ja') then
    return jsonb_build_object('ok', true, 'ligado', false);
  end if;
  v_contas := public._levantar_ja_contas(v_uid);
  select coalesce(jsonb_agg(public._levantar_ja_linha(l) order by l.criado_em desc), '[]'::jsonb)
    into v_ult
    from public.levantamentos_ja l
   where l.id in (select x.id from public.levantamentos_ja x
                   where x.driver_id = v_uid order by x.criado_em desc limit 5);
  return jsonb_build_object(
    'ok', true,
    'ligado', true,
    'minimo_cents', public._levantar_ja_int('levantar_ja_minimo_cents', 1000, 100, 100000),
    'prazo_horas', public._levantar_ja_int('levantar_ja_prazo_horas', 24, 1, 168),
    'via', public._levantar_ja_via(v_uid),
    'bloqueio', public._levantar_ja_bloqueio(v_uid, v_contas),
    'contas', v_contas,
    'ultimos', v_ult);
end $$;

-- Pedir o levantamento. p_valor_cents null = tudo o que está disponível.
create or replace function public.levantar_ja_pedir(p_valor_cents integer default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_uid     uuid := auth.uid();
  v_contas  jsonb;
  v_bloq    text;
  v_min     integer := public._levantar_ja_int('levantar_ja_minimo_cents', 1000, 100, 100000);
  v_prazo   integer := public._levantar_ja_int('levantar_ja_prazo_horas', 24, 1, 168);
  v_disp    integer;
  v_valor   integer;
  v_via     text;
  v_payout  uuid;
  v_conta   text;
  v_nome    text;
  l         public.levantamentos_ja;
begin
  if v_uid is null then
    return jsonb_build_object('ok', false, 'erro', 'sem_sessao');
  end if;
  if not public._levantar_ja_bool('feature_levantar_ja') then
    return jsonb_build_object('ok', false, 'erro', 'desligado');
  end if;
  -- Um pedido de cada vez por estafeta (dois toques seguidos não dão dois levantamentos).
  perform pg_advisory_xact_lock(hashtextextended('levantar_ja:' || v_uid::text, 0));

  v_contas := public._levantar_ja_contas(v_uid);
  v_bloq := public._levantar_ja_bloqueio(v_uid, v_contas);
  if v_bloq is not null then
    return jsonb_build_object('ok', false, 'erro', v_bloq, 'contas', v_contas);
  end if;
  v_disp  := (v_contas ->> 'disponivel_cents')::integer;
  v_valor := coalesce(p_valor_cents, v_disp);
  if v_valor < v_min then
    return jsonb_build_object('ok', false, 'erro', 'abaixo_do_minimo', 'contas', v_contas);
  end if;
  if v_valor > v_disp then
    return jsonb_build_object('ok', false, 'erro', 'acima_do_disponivel', 'contas', v_contas);
  end if;

  insert into public.payouts (user_id, user_type, amount, status)
  values (v_uid::text, 'driver', round(v_valor / 100.0, 2), 'pending')
  returning id into v_payout;

  insert into public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
  values (v_uid::text, 'driver', null, -round(v_valor / 100.0, 2), 'payout', 'payout:' || v_payout::text);

  v_via := public._levantar_ja_via(v_uid);
  if v_via = 'stripe' then
    select stripe_account_id into v_conta from public.drivers where user_id = v_uid;
  end if;

  insert into public.levantamentos_ja (
    driver_id, payout_id, valor_cents, dia_lisboa, semana_inicio, via, estado, prazo_ate,
    calculo, stripe_account_id)
  values (
    v_uid, v_payout, v_valor, (now() at time zone 'Europe/Lisbon')::date,
    (v_contas ->> 'semana_inicio')::timestamptz, v_via,
    case v_via when 'stripe' then 'a_transferir' else 'na_fila' end,
    now() + make_interval(hours => v_prazo), v_contas, v_conta)
  returning * into l;

  if v_via = 'fila' then
    select coalesce(nullif(trim(name), ''), 'Estafeta') into v_nome from public.drivers where user_id = v_uid;
    perform public.notify_admin_event(
      'levantar_ja_pedido', 'medium',
      format('Levantar já: %s pediu %s € — pagar até %s', v_nome,
             to_char(v_valor / 100.0, 'FM999990.00'),
             to_char(l.prazo_ate at time zone 'Europe/Lisbon', 'DD/MM HH24:MI')),
      'levantamento', l.id::text,
      jsonb_build_object('valor_cents', v_valor, 'driver_id', v_uid, 'prazo_ate', l.prazo_ate),
      '/admin/levantar-ja');
  end if;

  return jsonb_build_object('ok', true, 'levantamento', public._levantar_ja_linha(l));
exception when unique_violation then
  return jsonb_build_object('ok', false, 'erro', 'ja_levantou_hoje');
end $$;

-- ── Stripe Connect (só a Edge Function, com a chave de serviço) ──────────────────
create or replace function public.levantar_ja_stripe_preparar(p_id uuid)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare l public.levantamentos_ja;
begin
  select * into l from public.levantamentos_ja where id = p_id;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if l.estado <> 'a_transferir' then
    return jsonb_build_object('ok', false, 'erro', 'estado_' || l.estado);
  end if;
  return jsonb_build_object(
    'ok', true, 'id', l.id, 'driver_id', l.driver_id, 'valor_cents', l.valor_cents,
    'stripe_account_id', l.stripe_account_id,
    'stripe_account_owner', (select d.stripe_account_owner from public.drivers d where d.user_id = l.driver_id),
    'idempotency_key', 'levantar_ja:' || l.id::text);
end $$;

-- Resultado da transferência. Falhou = vai para a fila do painel (o estafeta recebe na mesma).
create or replace function public.levantar_ja_stripe_resultado(
  p_id uuid, p_ok boolean, p_transfer_id text default null, p_erro text default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare l public.levantamentos_ja;
begin
  select * into l from public.levantamentos_ja where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if l.estado <> 'a_transferir' then
    -- Repetição do mesmo resultado (a Stripe devolve a mesma transferência): nada muda.
    return jsonb_build_object('ok', l.estado = 'pago' and l.stripe_transfer_id = p_transfer_id,
                              'estado', l.estado);
  end if;
  if p_ok then
    if nullif(trim(coalesce(p_transfer_id, '')), '') is null then
      raise exception 'transfer_id_em_falta' using errcode = '22023';
    end if;
    update public.levantamentos_ja
       set estado = 'pago', stripe_transfer_id = p_transfer_id, metodo = 'stripe',
           comprovativo = 'stripe:' || p_transfer_id, pago_em = now(), atualizado_em = now()
     where id = p_id returning * into l;
    update public.payouts set status = 'paid' where id = l.payout_id and status = 'pending';
  else
    update public.levantamentos_ja
       set estado = 'na_fila', via = 'fila', stripe_erro = left(coalesce(p_erro, 'erro'), 500),
           atualizado_em = now()
     where id = p_id returning * into l;
    perform public.notify_admin_event(
      'levantar_ja_pedido', 'medium',
      format('Levantar já: a transferência Stripe falhou; %s € passou para a fila (pagar até %s)',
             to_char(l.valor_cents / 100.0, 'FM999990.00'),
             to_char(l.prazo_ate at time zone 'Europe/Lisbon', 'DD/MM HH24:MI')),
      'levantamento', l.id::text, jsonb_build_object('erro', p_erro), '/admin/levantar-ja');
  end if;
  return jsonb_build_object('ok', true, 'estado', l.estado);
end $$;

-- ── Painel (admin, PT-BR) ─────────────────────────────────────────────────────
create or replace function public.admin_levantar_ja_resumo()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare v_dia_ini timestamptz :=
  date_trunc('day', now() at time zone 'Europe/Lisbon') at time zone 'Europe/Lisbon';
begin
  perform public._admin_op_guard();
  return jsonb_build_object(
    'ligado', public._levantar_ja_bool('feature_levantar_ja'),
    'stripe_ligado', public._levantar_ja_bool('levantar_ja_stripe_ligado'),
    'minimo_cents', public._levantar_ja_int('levantar_ja_minimo_cents', 1000, 100, 100000),
    'prazo_horas', public._levantar_ja_int('levantar_ja_prazo_horas', 24, 1, 168),
    'na_fila', (select count(*) from public.levantamentos_ja where estado = 'na_fila'),
    'na_fila_cents', (select coalesce(sum(valor_cents), 0) from public.levantamentos_ja where estado = 'na_fila'),
    'atrasados', (select count(*) from public.levantamentos_ja where estado = 'na_fila' and prazo_ate < now()),
    'a_transferir', (select count(*) from public.levantamentos_ja where estado = 'a_transferir'),
    'pagos_hoje_cents', (select coalesce(sum(valor_cents), 0) from public.levantamentos_ja
                          where estado = 'pago' and pago_em >= v_dia_ini),
    'pagos_7d_cents', (select coalesce(sum(valor_cents), 0) from public.levantamentos_ja
                        where estado = 'pago' and pago_em >= now() - interval '7 days'));
end $$;

create or replace function public.admin_levantar_ja_listar(p_estado text default null, p_dias integer default 30)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
begin
  perform public._admin_op_guard();
  return coalesce((
    select jsonb_agg(public._levantar_ja_linha(l) || jsonb_build_object(
             'nome', d.name, 'telefone', d.phone, 'mbway', d.mbway_phone, 'iban', d.iban,
             'driver_id', l.driver_id, 'payout_id', l.payout_id, 'comprovativo', l.comprovativo,
             'stripe_transfer_id', l.stripe_transfer_id, 'stripe_erro', l.stripe_erro,
             'atrasado', l.estado = 'na_fila' and l.prazo_ate < now(),
             'calculo', l.calculo)
           order by (l.estado = 'na_fila') desc, l.prazo_ate, l.criado_em desc)
      from public.levantamentos_ja l
      left join public.drivers d on d.user_id = l.driver_id
     where (p_estado is null or l.estado = p_estado)
       and l.criado_em >= now() - make_interval(days => least(greatest(coalesce(p_dias, 30), 1), 366))
  ), '[]'::jsonb);
end $$;

create or replace function public.admin_levantar_ja_marcar_pago(p_id uuid, p_metodo text, p_comprovativo text)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_admin record;
  l public.levantamentos_ja;
begin
  select * into v_admin from public._admin_op_guard();
  if coalesce(p_metodo, '') not in ('mbway', 'transferencia', 'outro') then
    return jsonb_build_object('ok', false, 'erro', 'metodo_invalido');
  end if;
  if length(trim(coalesce(p_comprovativo, ''))) < 3 then
    return jsonb_build_object('ok', false, 'erro', 'comprovativo_em_falta');
  end if;
  select * into l from public.levantamentos_ja where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if l.estado <> 'na_fila' then
    return jsonb_build_object('ok', false, 'erro', 'estado_' || l.estado);
  end if;
  update public.levantamentos_ja
     set estado = 'pago', metodo = p_metodo, comprovativo = trim(p_comprovativo),
         pago_em = now(), pago_por = v_admin.admin_id, atualizado_em = now()
   where id = p_id returning * into l;
  update public.payouts set status = 'paid' where id = l.payout_id and status = 'pending';
  perform public.log_admin_action('levantar_ja_pago', 'levantamento', l.id::text,
    jsonb_build_object('valor_cents', l.valor_cents, 'metodo', p_metodo,
                       'comprovativo', trim(p_comprovativo), 'driver_id', l.driver_id));
  return jsonb_build_object('ok', true, 'levantamento', public._levantar_ja_linha(l));
end $$;

create or replace function public.admin_levantar_ja_recusar(p_id uuid, p_motivo text)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare
  v_admin record;
  l public.levantamentos_ja;
begin
  select * into v_admin from public._admin_op_guard();
  if length(trim(coalesce(p_motivo, ''))) < 5 then
    return jsonb_build_object('ok', false, 'erro', 'motivo_em_falta');
  end if;
  select * into l from public.levantamentos_ja where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if l.estado <> 'na_fila' then
    return jsonb_build_object('ok', false, 'erro', 'estado_' || l.estado);
  end if;
  -- Se o acerto dessa semana já foi pago (com o desconto), recusar deixava o estafeta sem
  -- o dinheiro: aí paga-se o levantamento.
  if exists (select 1 from public.driver_weekly_settlements s
              where s.driver_id = l.driver_id and s.week_start_at = l.semana_inicio
                and s.status in ('paid', 'received')) then
    return jsonb_build_object('ok', false, 'erro', 'acerto_da_semana_ja_pago');
  end if;
  insert into public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
  values (l.driver_id::text, 'driver', null, round(l.valor_cents / 100.0, 2), 'payout',
          'payout_estorno:' || l.payout_id::text);
  update public.payouts set status = 'failed' where id = l.payout_id and status = 'pending';
  update public.levantamentos_ja
     set estado = 'recusado', motivo = trim(p_motivo), recusado_em = now(),
         recusado_por = v_admin.admin_id, atualizado_em = now()
   where id = p_id returning * into l;
  -- O valor volta ao acerto GRAVADO dessa semana (o fecho de segunda já pode ter gravado o
  -- net_balance com o desconto; recibos e lista do fecho leem esse valor). Só regrava se o
  -- acerto não estiver paid/received (já barrado acima).
  perform public.compute_driver_settlement(l.driver_id, l.semana_inicio, true);
  perform public.log_admin_action('levantar_ja_recusado', 'levantamento', l.id::text,
    jsonb_build_object('valor_cents', l.valor_cents, 'motivo', trim(p_motivo), 'driver_id', l.driver_id));
  return jsonb_build_object('ok', true, 'levantamento', public._levantar_ja_linha(l));
end $$;

-- Transferência Stripe parada há mais de 1 hora: volta à fila (o admin confirma na Stripe antes).
create or replace function public.admin_levantar_ja_voltar_fila(p_id uuid, p_motivo text)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $$
declare l public.levantamentos_ja;
begin
  perform public._admin_op_guard();
  if length(trim(coalesce(p_motivo, ''))) < 5 then
    return jsonb_build_object('ok', false, 'erro', 'motivo_em_falta');
  end if;
  select * into l from public.levantamentos_ja where id = p_id for update;
  if not found then return jsonb_build_object('ok', false, 'erro', 'nao_existe'); end if;
  if l.estado <> 'a_transferir' then
    return jsonb_build_object('ok', false, 'erro', 'estado_' || l.estado);
  end if;
  if l.criado_em > now() - interval '1 hour' then
    return jsonb_build_object('ok', false, 'erro', 'espera_uma_hora');
  end if;
  update public.levantamentos_ja
     set estado = 'na_fila', via = 'fila', stripe_erro = 'admin: ' || trim(p_motivo), atualizado_em = now()
   where id = p_id returning * into l;
  perform public.log_admin_action('levantar_ja_voltou_fila', 'levantamento', l.id::text,
    jsonb_build_object('motivo', trim(p_motivo)));
  return jsonb_build_object('ok', true, 'levantamento', public._levantar_ja_linha(l));
end $$;

-- ── Permissões (só das funções NOVAS deste ficheiro) ────────────────────────────
revoke all on function public._levantar_ja_bool(text) from public, anon, authenticated;
revoke all on function public._levantar_ja_int(text, integer, integer, integer) from public, anon, authenticated;
revoke all on function public._levantar_ja_contas(uuid) from public, anon, authenticated;
revoke all on function public._levantar_ja_via(uuid) from public, anon, authenticated;
revoke all on function public._levantar_ja_bloqueio(uuid, jsonb) from public, anon, authenticated;
revoke all on function public._levantar_ja_linha(public.levantamentos_ja) from public, anon, authenticated;
revoke all on function public.levantar_ja_saldo() from public, anon;
revoke all on function public.levantar_ja_pedir(integer) from public, anon;
revoke all on function public.levantar_ja_stripe_preparar(uuid) from public, anon, authenticated;
revoke all on function public.levantar_ja_stripe_resultado(uuid, boolean, text, text) from public, anon, authenticated;
revoke all on function public.admin_levantar_ja_resumo() from public, anon;
revoke all on function public.admin_levantar_ja_listar(text, integer) from public, anon;
revoke all on function public.admin_levantar_ja_marcar_pago(uuid, text, text) from public, anon;
revoke all on function public.admin_levantar_ja_recusar(uuid, text) from public, anon;
revoke all on function public.admin_levantar_ja_voltar_fila(uuid, text) from public, anon;

grant execute on function public.levantar_ja_saldo() to authenticated, service_role;
grant execute on function public.levantar_ja_pedir(integer) to authenticated;
grant execute on function public.levantar_ja_stripe_preparar(uuid) to service_role;
grant execute on function public.levantar_ja_stripe_resultado(uuid, boolean, text, text) to service_role;
grant execute on function public.admin_levantar_ja_resumo() to authenticated;
grant execute on function public.admin_levantar_ja_listar(text, integer) to authenticated;
grant execute on function public.admin_levantar_ja_marcar_pago(uuid, text, text) to authenticated;
grant execute on function public.admin_levantar_ja_recusar(uuid, text) to authenticated;
grant execute on function public.admin_levantar_ja_voltar_fila(uuid, text) to authenticated;
