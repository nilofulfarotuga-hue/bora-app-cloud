-- PROPOSTA-6 (01/12/2026, missão limpeza-extras-2026-11-30, adendo «mais tempo»), aplicada pela Claude.ai a 03/12/2026
-- com o "2, 3 e 4 autoriza" do Danilo (21:16). Diferenças para o ficheiro do ramo: sem a troca da restrição de estado
-- (precisa de DROP; a devolução manual fica à espera dela) e, no lugar das linhas de permissões, os ajudantes internos
-- passam a security invoker e cleaning_tempo_extra_devolvido tem guarda (só chave de serviço ou admin).
-- tempo_extra_ligado continua false.

insert into public.cleaning_qualidade_definicoes (chave, valor, descricao) values
  ('tempo_extra_janela_depois_min', '15'::jsonb, 'Minutos depois da hora de fim em que ainda se pode pedir mais tempo'),
  ('tempo_extra_folga_min',         '30'::jsonb, 'Folga entre o fim com tempo extra e a limpeza seguinte da profissional')
on conflict (chave) do nothing;

alter table public.cleaning_tempo_extra
  add column if not exists vagas               jsonb   not null default '[]'::jsonb,
  add column if not exists requer_autenticacao boolean not null default false,
  add column if not exists devolucao_motivo    text,
  add column if not exists devolucao_pagar_pro boolean,
  add column if not exists devolvido_por       uuid,
  add column if not exists devolvido_em        timestamptz,
  add column if not exists refund_id           text;

update public.cleaning_tempo_extra t
   set vagas = jsonb_build_array(jsonb_build_object('booking_id', t.booking_id, 'cleaner_id', t.cleaner_id,
                                                     'resposta', case when t.aceite_em is not null then 'aceite' end))
 where t.vagas = '[]'::jsonb;

create index if not exists cleaning_tempo_extra_vagas_idx on public.cleaning_tempo_extra using gin (vagas jsonb_path_ops);

create or replace function public._cleaning_tempo_extra_fim(p_booking_id uuid)
returns timestamptz language sql stable security definer set search_path to 'public' as $$
  select coalesce(b.started_at, b.scheduled_at) + make_interval(mins => b.duration_min)
    from cleaning_bookings b where b.id = p_booking_id;
$$;

create or replace function public._cleaning_hhmm(p_at timestamptz)
returns text language sql stable as $$ select to_char(p_at at time zone 'Europe/Lisbon', 'HH24:MI'); $$;

create or replace function public._cleaning_tempo_extra_vagas(p_booking_id uuid)
returns setof cleaning_bookings language sql stable security invoker set search_path to 'public' as $$
  select b.* from cleaning_bookings b0
    join cleaning_bookings b on (b.id = b0.id or (b0.team_group_id is not null and b.team_group_id = b0.team_group_id))
   where b0.id = p_booking_id and b.status = 'in_progress' and b.cleaner_id is not null
   order by b.team_slot;
$$;

create or replace function public._cleaning_tempo_extra_cabe(p_booking_id uuid)
returns jsonb language plpgsql stable security invoker set search_path to 'public' as $$
declare v_max int := public._cleaning_q_int('tempo_extra_max_horas', 3);
        v_folga int := public._cleaning_q_int('tempo_extra_folga_min', 30);
        v_usadas int; v_horas int; v_prox timestamptz; v_min_livres numeric; r record;
begin
  select coalesce(sum(horas), 0) into v_usadas from cleaning_tempo_extra t
   where (t.booking_id = p_booking_id or t.vagas @> jsonb_build_array(jsonb_build_object('booking_id', p_booking_id)))
     and t.estado in ('pedido','a_cobrar','pago');
  v_horas := least(2, greatest(0, v_max - v_usadas));
  for r in select v.id, v.cleaner_id, public._cleaning_tempo_extra_fim(v.id) fim from public._cleaning_tempo_extra_vagas(p_booking_id) v loop
    select min(b.scheduled_at) into v_prox from cleaning_bookings b
     where b.cleaner_id = r.cleaner_id and b.id <> r.id
       and b.status in ('scheduled','accepted','on_the_way','in_progress')
       and b.scheduled_at >= r.fim - interval '1 minute';
    if v_prox is not null then
      v_min_livres := extract(epoch from (v_prox - r.fim)) / 60.0 - v_folga;
      if floor(greatest(v_min_livres, 0) / 60) < v_horas then
        v_horas := floor(greatest(v_min_livres, 0) / 60)::int;
        return jsonb_build_object('horas', v_horas, 'motivo', 'outra_limpeza', 'proxima_as', v_prox);
      end if;
    end if;
  end loop;
  return jsonb_build_object('horas', v_horas, 'motivo', case when v_horas = 0 then 'maximo' end, 'proxima_as', null);
end $$;

create or replace function public._cleaning_tempo_extra_avisar(p_t cleaning_tempo_extra, p_tipo text)
returns void language plpgsql security invoker set search_path to 'public' as $$
declare v jsonb; v_user uuid; v_fim text;
begin
  v_fim := public._cleaning_hhmm(public._cleaning_tempo_extra_fim(p_t.booking_id));
  if p_tipo = 'pago' then
    perform public._cleaning_notify_user(p_t.client_user_id, 'cleaning_tempo_extra_pago',
      'Tempo extra confirmado ✅', 'Confirmado: a limpeza agora acaba às ' || v_fim || '.', p_t.booking_id::text);
    for v in select * from jsonb_array_elements(p_t.vagas) loop
      select user_id into v_user from cleaners where id = (v ->> 'cleaner_id')::uuid;
      perform public._cleaning_notify_user(v_user, 'cleaning_tempo_extra_pago',
        case when p_t.metodo = 'cash' then 'Combinado: mais ' || p_t.horas || ' h ✅' else 'Pago: mais ' || p_t.horas || ' h ✅' end,
        'Agora acaba às ' || v_fim || '. Recebes ' || public._cleaning_plan_euro(p_t.pro_cents)
          || case when p_t.metodo = 'cash' then ' (o cliente paga ' || public._cleaning_plan_euro(p_t.cents) || ' em dinheiro).' else '.' end,
        (v ->> 'booking_id'));
    end loop;
  elsif p_tipo = 'falhou' then
    perform public._cleaning_notify_user(p_t.client_user_id, 'cleaning_tempo_extra_falhou',
      'Tempo extra sem pagamento', 'O pagamento não passou. A limpeza acaba à hora marcada (' || v_fim || '). Não pagaste nada.',
      p_t.booking_id::text);
    for v in select * from jsonb_array_elements(p_t.vagas) loop
      select user_id into v_user from cleaners where id = (v ->> 'cleaner_id')::uuid;
      perform public._cleaning_notify_user(v_user, 'cleaning_tempo_extra_falhou',
        'Tempo extra sem pagamento', 'O pagamento não passou. Acabas à hora marcada (' || v_fim || ').', (v ->> 'booking_id'));
    end loop;
  elsif p_tipo = 'recusado' then
    perform public._cleaning_notify_user(p_t.client_user_id, 'cleaning_tempo_extra_recusado', 'Sem tempo extra',
      case when jsonb_array_length(p_t.vagas) > 1 then 'Uma das profissionais não pode ficar mais tempo hoje. Não pagas nada.'
           else 'A profissional não pode ficar mais tempo hoje. Não pagas nada.' end, p_t.booking_id::text);
  elsif p_tipo = 'expirado' then
    perform public._cleaning_notify_user(p_t.client_user_id, 'cleaning_tempo_extra_recusado', 'Sem tempo extra',
      'A profissional não respondeu a tempo. Não pagas nada.', p_t.booking_id::text);
  end if;
end $$;

create or replace function public.cleaning_tempo_extra_estado(p_booking_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_slot1 uuid; v_cli int; v_pro int; v_last4 text; v_n int; v_cabe jsonb; v_fim timestamptz;
        v_janela int := public._cleaning_q_int('tempo_extra_janela_depois_min', 15);
begin
  if not public._cleaning_photo_pode(p_booking_id::text) then
    raise exception 'booking_not_yours' using errcode = '42501';
  end if;
  select * into v_b from cleaning_bookings where id = p_booking_id;
  select b.id into v_slot1 from cleaning_bookings b
   where b.id = v_b.id or (v_b.team_group_id is not null and b.team_group_id = v_b.team_group_id)
   order by b.team_slot limit 1;
  select cliente_cents, pro_cents into v_cli, v_pro from public._cleaning_preco_hora(v_slot1);
  select count(*) into v_n from public._cleaning_tempo_extra_vagas(v_slot1);
  v_fim := public._cleaning_tempo_extra_fim(v_slot1);
  v_cabe := public._cleaning_tempo_extra_cabe(v_slot1);
  if v_b.plan_id is not null then
    select card_last4 into v_last4 from cleaning_plans where id = v_b.plan_id and stripe_payment_method_id is not null;
  end if;
  return jsonb_build_object(
    'ligado', public._cleaning_q_bool('tempo_extra_ligado', false),
    'booking_id', v_slot1,
    'em_curso', v_b.status = 'in_progress',
    'equipa', coalesce(v_b.team_size, 1) > 1,
    'profissionais', greatest(v_n, 1),
    'acaba_as', v_fim,
    'janela_ate', v_fim + make_interval(mins => v_janela),
    'dentro_da_janela', now() <= v_fim + make_interval(mins => v_janela),
    'horas_restantes', (v_cabe ->> 'horas')::int,
    'limite_motivo', v_cabe ->> 'motivo',
    'proxima_as', v_cabe -> 'proxima_as',
    'cents_por_hora', v_cli,
    'pro_cents_por_hora', v_pro,
    'cartao_last4', v_last4,
    'metodo_reserva', v_b.payment_method,
    'aceita_dinheiro', coalesce(v_b.team_size, 1) = 1,
    'pedidos', coalesce((select jsonb_agg(public._cleaning_tempo_extra_json(t) order by t.created_at desc)
                           from cleaning_tempo_extra t
                          where t.booking_id = v_slot1
                             or t.vagas @> jsonb_build_array(jsonb_build_object('booking_id', p_booking_id))), '[]'::jsonb));
end $$;

create or replace function public.cleaning_tempo_extra_pedir(
  p_booking_id uuid, p_horas integer, p_metodo text, p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_t cleaning_tempo_extra; v_cli int; v_pro int; v_n int; v_cabe jsonb; v_fim timestamptz;
        v_resp int := public._cleaning_q_int('tempo_extra_resposta_min', 5);
        v_janela int := public._cleaning_q_int('tempo_extra_janela_depois_min', 15);
        v_vagas jsonb; v jsonb; v_user uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if not public._cleaning_q_bool('tempo_extra_ligado', false) then raise exception 'tempo_extra_desligado'; end if;
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then raise exception 'chave_invalida'; end if;

  select * into v_t from cleaning_tempo_extra where idempotency_key = p_idempotency_key;
  if v_t.id is not null then return public._cleaning_tempo_extra_json(v_t); end if;

  select * into v_b from cleaning_bookings where id = p_booking_id;
  if v_b.id is null then raise exception 'booking_not_found'; end if;
  if v_b.client_user_id <> auth.uid() then raise exception 'booking_not_yours' using errcode = '42501'; end if;
  if v_b.team_group_id is not null and coalesce(v_b.team_slot, 1) <> 1 then
    select * into v_b from cleaning_bookings where team_group_id = v_b.team_group_id and team_slot = 1;
  end if;
  select * into v_b from cleaning_bookings where id = v_b.id for update;
  if v_b.status <> 'in_progress' then raise exception 'so_com_a_limpeza_em_curso'; end if;
  v_fim := public._cleaning_tempo_extra_fim(v_b.id);
  if now() > v_fim + make_interval(mins => v_janela) then raise exception 'ja_passou_a_hora_de_fim'; end if;
  if p_horas not in (1, 2) then raise exception 'horas_invalidas'; end if;
  if p_metodo not in ('card','mbway','cash') then raise exception 'metodo_invalido'; end if;
  if p_metodo = 'cash' and coalesce(v_b.team_size, 1) > 1 then raise exception 'equipa_so_cartao_ou_mbway'; end if;
  if p_metodo = 'card' and not exists (select 1 from cleaning_plans p where p.id = v_b.plan_id and p.stripe_payment_method_id is not null) then
    raise exception 'sem_cartao_guardado';
  end if;
  if exists (select 1 from cleaning_tempo_extra where booking_id = v_b.id and estado in ('pedido','a_cobrar')) then
    raise exception 'ja_ha_um_pedido_em_curso';
  end if;
  v_cabe := public._cleaning_tempo_extra_cabe(v_b.id);
  if p_horas > (v_cabe ->> 'horas')::int then
    if v_cabe ->> 'motivo' = 'outra_limpeza' then
      raise exception 'profissional_tem_outra_limpeza: so da % h', v_cabe ->> 'horas';
    end if;
    raise exception 'maximo_de_horas: %', public._cleaning_q_int('tempo_extra_max_horas', 3);
  end if;

  select jsonb_agg(jsonb_build_object('booking_id', v.id, 'cleaner_id', v.cleaner_id, 'resposta', null) order by v.team_slot), count(*)
    into v_vagas, v_n from public._cleaning_tempo_extra_vagas(v_b.id) v;
  if coalesce(v_n, 0) = 0 then raise exception 'so_com_a_limpeza_em_curso'; end if;

  select cliente_cents, pro_cents into v_cli, v_pro from public._cleaning_preco_hora(v_b.id);
  insert into cleaning_tempo_extra (booking_id, client_user_id, cleaner_id, horas, minutos, cents, pro_cents,
                                    metodo, idempotency_key, responder_ate, ultimo_ping_em, vagas)
  values (v_b.id, v_b.client_user_id, v_b.cleaner_id, p_horas, p_horas * 60, p_horas * v_cli * v_n, p_horas * v_pro,
          p_metodo, p_idempotency_key, now() + make_interval(mins => v_resp), now(), v_vagas)
  returning * into v_t;

  for v in select * from jsonb_array_elements(v_vagas) loop
    select user_id into v_user from cleaners where id = (v ->> 'cleaner_id')::uuid;
    perform public._cleaning_notify_user(v_user, 'cleaning_tempo_extra',
      'A cliente pediu mais ' || p_horas || ' h ⏰',
      'Até às ' || public._cleaning_hhmm(v_fim + make_interval(mins => p_horas * 60)) || '. Ganhas mais '
        || public._cleaning_plan_euro(p_horas * v_pro) || '. Aceitar ou Não posso? Tens ' || v_resp || ' minutos.',
      (v ->> 'booking_id'));
  end loop;
  return public._cleaning_tempo_extra_json(v_t);
end $$;

create or replace function public.cleaning_tempo_extra_responder(p_id uuid, p_aceitar boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra; v_mb int := public._cleaning_q_int('tempo_extra_mbway_min', 10);
        v_minha jsonb; v_choca boolean := false; v_pendentes int;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  select v into v_minha from jsonb_array_elements(v_t.vagas) v
   where exists (select 1 from cleaners c where c.id = (v ->> 'cleaner_id')::uuid and c.user_id = auth.uid());
  if v_minha is null then raise exception 'pedido_nao_e_teu' using errcode = '42501'; end if;
  if v_t.estado <> 'pedido' then return public._cleaning_tempo_extra_json(v_t); end if;
  if now() > v_t.responder_ate then
    update cleaning_tempo_extra set estado = 'expirado', updated_at = now() where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_avisar(v_t, 'expirado');
    return public._cleaning_tempo_extra_json(v_t);
  end if;

  if p_aceitar then
    v_choca := exists (
      select 1 from cleaning_bookings b
       where b.cleaner_id = (v_minha ->> 'cleaner_id')::uuid and b.id <> (v_minha ->> 'booking_id')::uuid
         and b.status in ('scheduled','accepted','on_the_way','in_progress')
         and b.scheduled_at < public._cleaning_tempo_extra_fim((v_minha ->> 'booking_id')::uuid)
                              + make_interval(mins => v_t.minutos + public._cleaning_q_int('tempo_extra_folga_min', 30))
         and b.scheduled_at >= public._cleaning_tempo_extra_fim((v_minha ->> 'booking_id')::uuid) - interval '1 minute');
  end if;

  if not p_aceitar or v_choca then
    update cleaning_tempo_extra
       set estado = 'recusado', erro = case when v_choca then 'outra_limpeza_a_seguir' end,
           vagas = (select jsonb_agg(case when v ->> 'booking_id' = v_minha ->> 'booking_id'
                                          then v || jsonb_build_object('resposta', 'recusado') else v end)
                      from jsonb_array_elements(vagas) v),
           updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_avisar(v_t, 'recusado');
    return public._cleaning_tempo_extra_json(v_t);
  end if;

  update cleaning_tempo_extra
     set vagas = (select jsonb_agg(case when v ->> 'booking_id' = v_minha ->> 'booking_id'
                                        then v || jsonb_build_object('resposta', 'aceite') else v end)
                    from jsonb_array_elements(vagas) v),
         updated_at = now()
   where id = p_id returning * into v_t;
  select count(*) into v_pendentes from jsonb_array_elements(v_t.vagas) v where coalesce(v ->> 'resposta', '') <> 'aceite';
  if v_pendentes > 0 then return public._cleaning_tempo_extra_json(v_t); end if;

  if v_t.metodo = 'cash' then
    update cleaning_tempo_extra set estado = 'pago', aceite_em = now(), pago_em = now(), updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_aplicar(v_t.id);
  else
    update cleaning_tempo_extra set estado = 'a_cobrar', aceite_em = now(),
           pagar_ate = now() + make_interval(mins => case when v_t.metodo = 'mbway' then v_mb else 5 end),
           updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_notify_user(v_t.client_user_id, 'cleaning_tempo_extra_aceite',
      'A profissional aceitou ✅',
      case when v_t.metodo = 'mbway' then 'Paga ' || public._cleaning_plan_euro(v_t.cents) || ' por MB Way na app.'
           else 'Vamos cobrar ' || public._cleaning_plan_euro(v_t.cents) || ' no cartão guardado.' end,
      v_t.booking_id::text);
  end if;
  return public._cleaning_tempo_extra_json(v_t);
end $$;

create or replace function public._cleaning_tempo_extra_aplicar(p_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  update cleaning_tempo_extra set aplicado_em = now()
   where id = p_id and estado = 'pago' and aplicado_em is null
  returning * into v_t;
  if v_t.id is null then return; end if;
  update cleaning_bookings b set
    duration_min          = b.duration_min + v_t.minutos,
    tempo_extra_min       = b.tempo_extra_min + v_t.minutos,
    tempo_extra_cents     = b.tempo_extra_cents + case when b.id = v_t.booking_id then v_t.cents else 0 end,
    tempo_extra_pro_cents = b.tempo_extra_pro_cents + v_t.pro_cents,
    updated_at            = now()
  where b.id in (select (v ->> 'booking_id')::uuid from jsonb_array_elements(v_t.vagas) v);
  insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (null, 'cleaning_tempo_extra_aplicado', 'cleaning_tempo_extra', p_id::text,
          jsonb_build_object('booking_id', v_t.booking_id, 'vagas', v_t.vagas, 'minutos', v_t.minutos,
                             'cents', v_t.cents, 'pro_cents', v_t.pro_cents, 'metodo', v_t.metodo));
  perform public._cleaning_tempo_extra_avisar(v_t, 'pago');
end $$;

create or replace function public.cleaning_tempo_extra_para_cobrar(p_id uuid, p_user_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra; v_p cleaning_plans; v_b cleaning_bookings; v_quem text;
begin
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.client_user_id = p_user_id then
    v_quem := 'cliente';
  elsif v_t.metodo = 'card' and exists (
          select 1 from jsonb_array_elements(v_t.vagas) v join cleaners c on c.id = (v ->> 'cleaner_id')::uuid
           where c.user_id = p_user_id) then
    v_quem := 'profissional';
  else
    raise exception 'pedido_nao_encontrado';
  end if;
  if v_t.estado in ('a_devolver') then
    return jsonb_build_object('estado', v_t.estado, 'quem', v_quem, 'metodo', v_t.metodo, 'amount_cents', v_t.cents,
      'payment_intent_id', v_t.payment_intent_id, 'stripe_account', v_t.stripe_account,
      'stripe_refund_key', 'cleaning-tempo-extra-refund-' || v_t.id::text);
  end if;
  if v_t.estado <> 'a_cobrar' then return jsonb_build_object('estado', v_t.estado, 'quem', v_quem); end if;
  if now() > v_t.pagar_ate then
    update cleaning_tempo_extra set estado = 'falhou', erro = 'prazo_de_pagamento', updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_avisar(v_t, 'falhou');
    return jsonb_build_object('estado', 'falhou', 'quem', v_quem);
  end if;
  select * into v_b from cleaning_bookings where id = v_t.booking_id;
  select * into v_p from cleaning_plans where id = v_b.plan_id;
  return jsonb_build_object(
    'estado', v_t.estado, 'quem', v_quem, 'metodo', v_t.metodo, 'amount_cents', v_t.cents,
    'stripe_idempotency_key', 'cleaning-tempo-extra-' || v_t.id::text,
    'stripe_account', case when v_t.metodo = 'card' then coalesce(v_p.stripe_account, 'empresa')
                           else coalesce(v_b.stripe_account, 'pessoal') end,
    'customer_id', v_p.stripe_customer_id, 'payment_method_id', v_p.stripe_payment_method_id,
    'payment_intent_id', v_t.payment_intent_id, 'requer_autenticacao', v_t.requer_autenticacao,
    'booking_id', v_t.booking_id, 'horas', v_t.horas);
end $$;

create or replace function public.cleaning_tempo_extra_resultado(
  p_id uuid, p_outcome text, p_payment_intent_id text, p_stripe_account text, p_erro text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.estado = 'pago' then return public._cleaning_tempo_extra_json(v_t); end if;
  if p_outcome = 'processing' then
    update cleaning_tempo_extra set payment_intent_id = coalesce(p_payment_intent_id, payment_intent_id),
           stripe_account = coalesce(p_stripe_account, stripe_account), updated_at = now()
     where id = p_id returning * into v_t;
  elsif p_outcome = 'requires_action' and v_t.estado = 'a_cobrar' then
    update cleaning_tempo_extra set requer_autenticacao = true,
           payment_intent_id = coalesce(p_payment_intent_id, payment_intent_id),
           stripe_account = coalesce(p_stripe_account, stripe_account),
           pagar_ate = greatest(pagar_ate, now() + make_interval(mins => public._cleaning_q_int('tempo_extra_mbway_min', 10))),
           updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_notify_user(v_t.client_user_id, 'cleaning_tempo_extra_autenticar',
      'Confirma o pagamento 🔒', 'O teu banco pede confirmação para pagar ' || public._cleaning_plan_euro(v_t.cents)
        || ' do tempo extra. Abre a app e confirma.', v_t.booking_id::text);
  elsif p_outcome = 'succeeded' and v_t.estado in ('a_cobrar','falhou') then
    update cleaning_tempo_extra set estado = 'pago', pago_em = now(), requer_autenticacao = false,
           payment_intent_id = coalesce(p_payment_intent_id, payment_intent_id),
           stripe_account = coalesce(p_stripe_account, stripe_account), erro = null, updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_aplicar(p_id);
  elsif p_outcome = 'failed' and v_t.estado = 'a_cobrar' then
    update cleaning_tempo_extra set estado = 'falhou', erro = left(p_erro, 300), updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_avisar(v_t, 'falhou');
  end if;
  return public._cleaning_tempo_extra_json(v_t);
end $$;

create or replace function public._cleaning_cron_tempo_extra()
returns void language plpgsql security definer set search_path to 'public' as $$
declare r cleaning_tempo_extra; v jsonb; v_user uuid;
begin
  for r in update cleaning_tempo_extra set estado = 'expirado', updated_at = now()
            where estado = 'pedido' and now() > responder_ate returning * loop
    perform public._cleaning_tempo_extra_avisar(r, 'expirado');
  end loop;
  for r in update cleaning_tempo_extra set ultimo_ping_em = now()
            where estado = 'pedido' and ultimo_ping_em < now() - interval '50 seconds' returning * loop
    for v in select * from jsonb_array_elements(r.vagas) where coalesce(value ->> 'resposta', '') <> 'aceite' loop
      select user_id into v_user from cleaners where id = (v ->> 'cleaner_id')::uuid;
      perform public._cleaning_notify_user(v_user, 'cleaning_tempo_extra',
        'A cliente pediu mais ' || r.horas || ' h ⏰',
        'Até às ' || public._cleaning_hhmm(public._cleaning_tempo_extra_fim((v ->> 'booking_id')::uuid)
                                            + make_interval(mins => r.minutos)) || '. Aceitar ou Não posso?',
        (v ->> 'booking_id'));
    end loop;
  end loop;
  for r in update cleaning_tempo_extra set estado = 'falhou', erro = 'prazo_de_pagamento', updated_at = now()
            where estado = 'a_cobrar' and now() > pagar_ate returning * loop
    perform public._cleaning_tempo_extra_avisar(r, 'falhou');
  end loop;
end $$;

create or replace function public.admin_cleaning_tempo_extra_devolver(p_id uuid, p_motivo text, p_pagar_profissional boolean default true)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  if coalesce(length(trim(p_motivo)), 0) < 5 then raise exception 'motivo_obrigatorio'; end if;
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.estado in ('a_devolver','devolvido') then return public._cleaning_tempo_extra_json(v_t); end if;
  if v_t.estado <> 'pago' then raise exception 'so_se_devolve_o_que_foi_pago: %', v_t.estado; end if;
  update cleaning_tempo_extra
     set estado = 'a_devolver',
         devolucao_motivo = p_motivo, devolucao_pagar_pro = p_pagar_profissional,
         devolvido_por = auth.uid(), updated_at = now()
   where id = p_id returning * into v_t;
  insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  values (auth.uid(), 'cleaning_tempo_extra_devolver', 'cleaning_tempo_extra', p_id::text,
          jsonb_build_object('motivo', p_motivo, 'pagar_profissional', p_pagar_profissional,
                             'cents', v_t.cents, 'metodo', v_t.metodo));
  if v_t.metodo = 'cash' then
    perform public.cleaning_tempo_extra_devolvido(p_id, true, null, 'dinheiro: devolver à mão ao cliente');
    select * into v_t from cleaning_tempo_extra where id = p_id;
  end if;
  return public._cleaning_tempo_extra_json(v_t);
end $$;

create or replace function public.cleaning_tempo_extra_devolvido(p_id uuid, p_ok boolean, p_refund_id text, p_erro text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  -- só a Edge (chave de serviço) ou um admin (03/12: guarda no lugar das permissões)
  if coalesce(auth.role(), '') <> 'service_role' and not public.is_admin() then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.estado <> 'a_devolver' then return public._cleaning_tempo_extra_json(v_t); end if;
  if not p_ok then
    update cleaning_tempo_extra set estado = 'pago', erro = left('devolucao: ' || coalesce(p_erro, ''), 300), updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_notify_admin('Devolução do tempo extra falhou', 'Pedido ' || p_id || ': ' || coalesce(p_erro, ''));
    return public._cleaning_tempo_extra_json(v_t);
  end if;
  update cleaning_tempo_extra set estado = 'devolvido', devolvido_em = now(), refund_id = p_refund_id,
         erro = p_erro, updated_at = now()
   where id = p_id returning * into v_t;
  update cleaning_bookings b set
    tempo_extra_cents     = greatest(0, b.tempo_extra_cents - case when b.id = v_t.booking_id then v_t.cents else 0 end),
    tempo_extra_pro_cents = case when coalesce(v_t.devolucao_pagar_pro, true) then b.tempo_extra_pro_cents
                                 else greatest(0, b.tempo_extra_pro_cents - v_t.pro_cents) end,
    updated_at = now()
  where b.id in (select (v ->> 'booking_id')::uuid from jsonb_array_elements(v_t.vagas) v);
  perform public._cleaning_notify_user(v_t.client_user_id, 'cleaning_tempo_extra_devolvido', 'Tempo extra devolvido',
    'Devolvemos ' || public._cleaning_plan_euro(v_t.cents) || ' do tempo extra'
      || case when v_t.metodo = 'cash' then '.' else ' ao meio de pagamento que usaste.' end, v_t.booking_id::text);
  return public._cleaning_tempo_extra_json(v_t);
end $$;

create or replace function public.admin_cleaning_tempo_extra(p_dias integer default 30)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(public._cleaning_tempo_extra_json(t)
                                    || jsonb_build_object('cleaner_nome', c.name,
                                                          'profissionais', jsonb_array_length(t.vagas))
                                    order by t.created_at desc)
                     from cleaning_tempo_extra t left join cleaners c on c.id = t.cleaner_id
                    where t.created_at > now() - make_interval(days => greatest(1, least(p_dias, 365)))), '[]'::jsonb);
end $$;

grant execute on function public.cleaning_tempo_extra_estado(uuid) to authenticated;
grant execute on function public.cleaning_tempo_extra_pedir(uuid, integer, text, text) to authenticated;
grant execute on function public.cleaning_tempo_extra_responder(uuid, boolean) to authenticated;
grant execute on function public.admin_cleaning_tempo_extra(integer) to authenticated;
grant execute on function public.admin_cleaning_tempo_extra_devolver(uuid, text, boolean) to authenticated;
