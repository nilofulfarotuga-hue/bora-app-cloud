-- Aplicada em produção pela Claude.ai a 30/11/2026 (versão 20261130204526), com o "eu autorizo os três" do Danilo (20:26).
-- Cópia da PROPOSTA-4 (texto de aplicação igual; só o cabeçalho e o bloco de provas do fim mudam).
-- PROPOSTA (NÃO APLICADA) · 30/11/2026 · missão limpeza-extras-2026-11-30, adendo de 05:47
-- Botão «Precisa de mais tempo?» com a limpeza EM CURSO:
--   · +1 h ou +2 h, no máximo 3 h a mais por limpeza (definição tempo_extra_max_horas).
--   · A PROFISSIONAL ACEITA PRIMEIRO: chamada persistente durante 5 min (push repetido a cada
--     minuto + cartão em ecrã inteiro na app) e conferência com a limpeza seguinte dela.
--   · Só depois de aceite se cobra: cartão guardado (off_session, chave idempotente), MB Way
--     (10 min para aprovar) ou dinheiro (confirma logo; ela recebe na hora).
--   · A hora a mais só fica marcada na agenda dela DEPOIS de pago.
--   · Recibo: linha «Tempo extra».
--   · Preço = horas × preço/h da reserva ou do plano (_cleaning_preco_hora, PROPOSTA-2). NÃO há
--     preço novo. O total original da reserva NÃO muda (um cartão retido não pode ser capturado
--     acima do que reteve): o tempo extra é uma cobrança à parte, guardada em tempo_extra_*.
--
-- MEXE EM DINHEIRO → a Claude.ai revê e aplica. Depende das PROPOSTAS 1 e 2.
-- Edge Function que cobra: supabase/functions/cleaning-tempo-extra/ (também PROPOSTA, não publicada).
-- COMO APLICAR: apply_migration limpeza_mais_tempo; copiar para supabase/migrations; publicar a
-- Edge cleaning-tempo-extra (verify_jwt = true); agendar o cron (fim do ficheiro).
-- A CONFIRMAR: o acerto semanal da profissional tem de somar tempo_extra_pro_cents (cartão/MB Way);
-- em dinheiro ela já recebeu do cliente e a parte da Bora entra como dívida em dinheiro (igual às
-- limpezas pagas em dinheiro).

insert into public.cleaning_qualidade_definicoes (chave, valor, descricao) values
  ('tempo_extra_ligado',     'false'::jsonb, 'Botão «Precisa de mais tempo?» visível ao cliente com a limpeza em curso'),
  ('tempo_extra_max_horas',  '3'::jsonb,     'Máximo de horas a mais por limpeza'),
  ('tempo_extra_resposta_min','5'::jsonb,    'Minutos que a profissional tem para aceitar (chamada persistente)'),
  ('tempo_extra_mbway_min',  '10'::jsonb,    'Minutos para o cliente aprovar o MB Way')
on conflict (chave) do nothing;

alter table public.cleaning_bookings
  add column if not exists tempo_extra_min       integer not null default 0,
  add column if not exists tempo_extra_cents     integer not null default 0,
  add column if not exists tempo_extra_pro_cents integer not null default 0;

create table if not exists public.cleaning_tempo_extra (
  id               uuid primary key default gen_random_uuid(),
  booking_id       uuid not null references public.cleaning_bookings(id),
  client_user_id   uuid not null,
  cleaner_id       uuid not null,
  horas            integer not null check (horas between 1 and 3),
  minutos          integer not null,
  cents            integer not null check (cents >= 0),
  pro_cents        integer not null check (pro_cents >= 0),
  metodo           text not null check (metodo in ('card','mbway','cash')),
  estado           text not null default 'pedido'
                   check (estado in ('pedido','recusado','expirado','a_cobrar','pago','falhou','cancelado')),
  idempotency_key  text not null unique,
  responder_ate    timestamptz not null,
  pagar_ate        timestamptz,
  aceite_em        timestamptz,
  pago_em          timestamptz,
  aplicado_em      timestamptz,
  ultimo_ping_em   timestamptz,
  stripe_account   text,
  payment_intent_id text,
  erro             text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index if not exists cleaning_tempo_extra_booking_idx on public.cleaning_tempo_extra (booking_id, estado);
alter table public.cleaning_tempo_extra enable row level security;

-- A profissional tem outra limpeza a seguir que choca com +p_min? (a própria reserva fica de fora)
create or replace function public._cleaning_tempo_extra_choca(p_booking_id uuid, p_min integer)
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (
    select 1 from cleaning_bookings b0
      join cleaning_bookings b on b.cleaner_id = b0.cleaner_id and b.id <> b0.id
     where b0.id = p_booking_id
       and b.status in ('scheduled','accepted','on_the_way','in_progress')
       and tstzrange(b.scheduled_at, b.scheduled_at + make_interval(mins => b.duration_min))
           && tstzrange(b0.scheduled_at + make_interval(mins => b0.duration_min),
                        b0.scheduled_at + make_interval(mins => b0.duration_min + p_min)));
$$;

create or replace function public._cleaning_tempo_extra_json(p_t cleaning_tempo_extra)
returns jsonb language sql stable as $$
  select to_jsonb(p_t) - 'idempotency_key' - 'stripe_account';
$$;

-- Estado para o ecrã (cliente ou profissional da reserva)
create or replace function public.cleaning_tempo_extra_estado(p_booking_id uuid)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_cli int; v_pro int; v_usadas int; v_max int := public._cleaning_q_int('tempo_extra_max_horas', 3);
        v_last4 text;
begin
  if not public._cleaning_photo_pode(p_booking_id::text) then
    raise exception 'booking_not_yours' using errcode = '42501';
  end if;
  select * into v_b from cleaning_bookings where id = p_booking_id;
  select cliente_cents, pro_cents into v_cli, v_pro from public._cleaning_preco_hora(p_booking_id);
  select coalesce(sum(horas), 0) into v_usadas from cleaning_tempo_extra
   where booking_id = p_booking_id and estado in ('pedido','a_cobrar','pago');
  if v_b.plan_id is not null then
    select card_last4 into v_last4 from cleaning_plans where id = v_b.plan_id and stripe_payment_method_id is not null;
  end if;
  return jsonb_build_object(
    'ligado', public._cleaning_q_bool('tempo_extra_ligado', false),
    'em_curso', v_b.status = 'in_progress',
    'equipa', coalesce(v_b.team_size, 1) > 1,
    'horas_restantes', greatest(0, v_max - v_usadas),
    'cents_por_hora', v_cli,
    'pro_cents_por_hora', v_pro,
    'cartao_last4', v_last4,
    'metodo_reserva', v_b.payment_method,
    'pedidos', coalesce((select jsonb_agg(public._cleaning_tempo_extra_json(t) order by t.created_at desc)
                           from cleaning_tempo_extra t where t.booking_id = p_booking_id), '[]'::jsonb));
end $$;

-- 1) O cliente pede
create or replace function public.cleaning_tempo_extra_pedir(
  p_booking_id uuid, p_horas integer, p_metodo text, p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_b cleaning_bookings; v_t cleaning_tempo_extra; v_cli int; v_pro int; v_usadas int;
        v_max int := public._cleaning_q_int('tempo_extra_max_horas', 3);
        v_resp int := public._cleaning_q_int('tempo_extra_resposta_min', 5);
        v_cleaner_user uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  if not public._cleaning_q_bool('tempo_extra_ligado', false) then raise exception 'tempo_extra_desligado'; end if;
  if p_idempotency_key is null or length(p_idempotency_key) < 8 then raise exception 'chave_invalida'; end if;

  -- toque duplo / rede que cai: a mesma chave devolve o mesmo pedido
  select * into v_t from cleaning_tempo_extra where idempotency_key = p_idempotency_key;
  if v_t.id is not null then return public._cleaning_tempo_extra_json(v_t); end if;

  select * into v_b from cleaning_bookings where id = p_booking_id for update;
  if v_b.id is null then raise exception 'booking_not_found'; end if;
  if v_b.client_user_id <> auth.uid() then raise exception 'booking_not_yours' using errcode = '42501'; end if;
  if v_b.status <> 'in_progress' then raise exception 'so_com_a_limpeza_em_curso'; end if;
  if coalesce(v_b.team_size, 1) > 1 then raise exception 'tempo_extra_so_com_uma_profissional'; end if;
  if p_horas not in (1, 2) then raise exception 'horas_invalidas'; end if;
  if p_metodo not in ('card','mbway','cash') then raise exception 'metodo_invalido'; end if;
  if p_metodo = 'card' and not exists (select 1 from cleaning_plans p where p.id = v_b.plan_id and p.stripe_payment_method_id is not null) then
    raise exception 'sem_cartao_guardado';
  end if;
  if exists (select 1 from cleaning_tempo_extra where booking_id = p_booking_id and estado in ('pedido','a_cobrar')) then
    raise exception 'ja_ha_um_pedido_em_curso';
  end if;
  select coalesce(sum(horas), 0) into v_usadas from cleaning_tempo_extra where booking_id = p_booking_id and estado = 'pago';
  if v_usadas + p_horas > v_max then raise exception 'maximo_de_horas: %', v_max; end if;
  if public._cleaning_tempo_extra_choca(p_booking_id, p_horas * 60) then
    raise exception 'profissional_tem_outra_limpeza';
  end if;

  select cliente_cents, pro_cents into v_cli, v_pro from public._cleaning_preco_hora(p_booking_id);
  insert into cleaning_tempo_extra (booking_id, client_user_id, cleaner_id, horas, minutos, cents, pro_cents,
                                    metodo, idempotency_key, responder_ate, ultimo_ping_em)
  values (v_b.id, v_b.client_user_id, v_b.cleaner_id, p_horas, p_horas * 60, p_horas * v_cli, p_horas * v_pro,
          p_metodo, p_idempotency_key, now() + make_interval(mins => v_resp), now())
  returning * into v_t;

  select user_id into v_cleaner_user from cleaners where id = v_b.cleaner_id;
  perform public._cleaning_notify_user(v_cleaner_user, 'cleaning_tempo_extra',
    'O cliente pede mais ' || p_horas || ' h ⏰',
    'Ganhas mais ' || public._cleaning_plan_euro(p_horas * v_pro) || '. Aceitas? Tens ' || v_resp || ' minutos para responder.',
    v_b.id::text);
  return public._cleaning_tempo_extra_json(v_t);
end $$;

-- 2) A profissional responde
create or replace function public.cleaning_tempo_extra_responder(p_id uuid, p_aceitar boolean)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra; v_mb int := public._cleaning_q_int('tempo_extra_mbway_min', 10);
begin
  if auth.uid() is null then raise exception 'not_authenticated' using errcode = '42501'; end if;
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if not exists (select 1 from cleaners c where c.id = v_t.cleaner_id and c.user_id = auth.uid()) then
    raise exception 'pedido_nao_e_teu' using errcode = '42501';
  end if;
  if v_t.estado <> 'pedido' then return public._cleaning_tempo_extra_json(v_t); end if;   -- idempotente
  if now() > v_t.responder_ate then
    update cleaning_tempo_extra set estado = 'expirado', updated_at = now() where id = p_id returning * into v_t;
    return public._cleaning_tempo_extra_json(v_t);
  end if;

  if not p_aceitar then
    update cleaning_tempo_extra set estado = 'recusado', updated_at = now() where id = p_id returning * into v_t;
    perform public._cleaning_notify_user(v_t.client_user_id, 'cleaning_tempo_extra_recusado',
      'Sem tempo extra', 'A profissional não pode ficar mais tempo hoje. Não pagas nada.', v_t.booking_id::text);
    return public._cleaning_tempo_extra_json(v_t);
  end if;

  if public._cleaning_tempo_extra_choca(v_t.booking_id, v_t.minutos) then
    update cleaning_tempo_extra set estado = 'recusado', erro = 'outra_limpeza_a_seguir', updated_at = now()
     where id = p_id returning * into v_t;
    return public._cleaning_tempo_extra_json(v_t);
  end if;

  if v_t.metodo = 'cash' then
    update cleaning_tempo_extra set estado = 'pago', aceite_em = now(), pago_em = now(), updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_aplicar(v_t.id);
  else
    update cleaning_tempo_extra set estado = 'a_cobrar', aceite_em = now(),
           pagar_ate = now() + make_interval(mins => case when v_t.metodo = 'mbway' then v_mb else 5 end),
           updated_at = now()
     where id = p_id returning * into v_t;
  end if;
  perform public._cleaning_notify_user(v_t.client_user_id, 'cleaning_tempo_extra_aceite',
    'A profissional aceitou ✅',
    case when v_t.metodo = 'cash' then 'Fica mais ' || v_t.horas || ' h. Pagas ' || public._cleaning_plan_euro(v_t.cents) || ' em dinheiro.'
         else 'Confirma o pagamento de ' || public._cleaning_plan_euro(v_t.cents) || ' na app.' end,
    v_t.booking_id::text);
  return public._cleaning_tempo_extra_json(v_t);
end $$;

-- 3) Depois de pago: a hora fica marcada e o recibo ganha «Tempo extra» (idempotente)
create or replace function public._cleaning_tempo_extra_aplicar(p_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra;
begin
  -- só uma vez: aplicado_em marca-se na mesma instrução que escolhe o pedido
  update cleaning_tempo_extra set aplicado_em = now()
   where id = p_id and estado = 'pago' and aplicado_em is null
  returning * into v_t;
  if v_t.id is null then return; end if;
  update cleaning_bookings b set
    duration_min          = b.duration_min + v_t.minutos,
    tempo_extra_min       = b.tempo_extra_min + v_t.minutos,
    tempo_extra_cents     = b.tempo_extra_cents + v_t.cents,
    tempo_extra_pro_cents = b.tempo_extra_pro_cents + v_t.pro_cents,
    updated_at            = now()
  where b.id = v_t.booking_id;
  if found then
    insert into admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
    values (null, 'cleaning_tempo_extra_aplicado', 'cleaning_tempo_extra', p_id::text,
            jsonb_build_object('booking_id', v_t.booking_id, 'minutos', v_t.minutos, 'cents', v_t.cents, 'metodo', v_t.metodo));
  end if;
end $$;

-- 4) O que a Edge cleaning-tempo-extra precisa para cobrar (só servidor)
create or replace function public.cleaning_tempo_extra_para_cobrar(p_id uuid, p_user_id uuid)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra; v_p cleaning_plans; v_b cleaning_bookings;
begin
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null or v_t.client_user_id <> p_user_id then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.estado <> 'a_cobrar' then return jsonb_build_object('estado', v_t.estado); end if;
  if now() > v_t.pagar_ate then
    update cleaning_tempo_extra set estado = 'falhou', erro = 'prazo_de_pagamento', updated_at = now() where id = p_id;
    return jsonb_build_object('estado', 'falhou');
  end if;
  select * into v_b from cleaning_bookings where id = v_t.booking_id;
  select * into v_p from cleaning_plans where id = v_b.plan_id;
  return jsonb_build_object(
    'estado', v_t.estado, 'metodo', v_t.metodo, 'amount_cents', v_t.cents,
    'stripe_idempotency_key', 'cleaning-tempo-extra-' || v_t.id::text,
    'stripe_account', case when v_t.metodo = 'card' then coalesce(v_p.stripe_account, 'empresa')
                           else coalesce(v_b.stripe_account, 'pessoal') end,
    'customer_id', v_p.stripe_customer_id, 'payment_method_id', v_p.stripe_payment_method_id,
    'payment_intent_id', v_t.payment_intent_id, 'booking_id', v_t.booking_id, 'horas', v_t.horas);
end $$;

-- 5) Resultado (só servidor). p_outcome: 'processing' (guarda o PI), 'succeeded', 'failed'
create or replace function public.cleaning_tempo_extra_resultado(
  p_id uuid, p_outcome text, p_payment_intent_id text, p_stripe_account text, p_erro text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_t cleaning_tempo_extra; v_cleaner_user uuid;
begin
  select * into v_t from cleaning_tempo_extra where id = p_id for update;
  if v_t.id is null then raise exception 'pedido_nao_encontrado'; end if;
  if v_t.estado = 'pago' then return public._cleaning_tempo_extra_json(v_t); end if;   -- idempotente
  if p_outcome = 'processing' then
    update cleaning_tempo_extra set payment_intent_id = coalesce(p_payment_intent_id, payment_intent_id),
           stripe_account = coalesce(p_stripe_account, stripe_account), updated_at = now()
     where id = p_id returning * into v_t;
  elsif p_outcome = 'succeeded' and v_t.estado in ('a_cobrar','falhou') then
    update cleaning_tempo_extra set estado = 'pago', pago_em = now(),
           payment_intent_id = coalesce(p_payment_intent_id, payment_intent_id),
           stripe_account = coalesce(p_stripe_account, stripe_account), erro = null, updated_at = now()
     where id = p_id returning * into v_t;
    perform public._cleaning_tempo_extra_aplicar(p_id);
    select user_id into v_cleaner_user from cleaners where id = v_t.cleaner_id;
    perform public._cleaning_notify_user(v_cleaner_user, 'cleaning_tempo_extra_pago',
      'Tempo extra pago ✅', 'O cliente pagou. Ficas mais ' || v_t.horas || ' h.', v_t.booking_id::text);
  elsif p_outcome = 'failed' and v_t.estado = 'a_cobrar' then
    update cleaning_tempo_extra set estado = 'falhou', erro = left(p_erro, 300), updated_at = now()
     where id = p_id returning * into v_t;
    select user_id into v_cleaner_user from cleaners where id = v_t.cleaner_id;
    perform public._cleaning_notify_user(v_cleaner_user, 'cleaning_tempo_extra_falhou',
      'Tempo extra sem pagamento', 'O pagamento não passou. Acaba à hora marcada.', v_t.booking_id::text);
  end if;
  return public._cleaning_tempo_extra_json(v_t);
end $$;

-- 6) Cron de minuto a minuto: chamada persistente, prazos
create or replace function public._cleaning_cron_tempo_extra()
returns void language plpgsql security definer set search_path to 'public' as $$
declare r record; v_cleaner_user uuid;
begin
  -- a profissional não respondeu a tempo
  for r in update cleaning_tempo_extra set estado = 'expirado', updated_at = now()
            where estado = 'pedido' and now() > responder_ate returning * loop
    perform public._cleaning_notify_user(r.client_user_id, 'cleaning_tempo_extra_recusado',
      'Sem tempo extra', 'A profissional não respondeu a tempo. Não pagas nada.', r.booking_id::text);
  end loop;
  -- chamada persistente: lembra a profissional a cada minuto enquanto não responde
  for r in update cleaning_tempo_extra set ultimo_ping_em = now()
            where estado = 'pedido' and ultimo_ping_em < now() - interval '50 seconds' returning * loop
    select user_id into v_cleaner_user from cleaners where id = r.cleaner_id;
    perform public._cleaning_notify_user(v_cleaner_user, 'cleaning_tempo_extra',
      'O cliente pede mais ' || r.horas || ' h ⏰', 'Responde na app: aceitas ou não?', r.booking_id::text);
  end loop;
  -- prazo de pagamento passou
  update cleaning_tempo_extra set estado = 'falhou', erro = 'prazo_de_pagamento', updated_at = now()
   where estado = 'a_cobrar' and now() > pagar_ate;
end $$;

-- 7) Painel
create or replace function public.admin_cleaning_tempo_extra(p_dias integer default 30)
returns jsonb language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then raise exception 'forbidden' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(public._cleaning_tempo_extra_json(t) || jsonb_build_object('cleaner_nome', c.name)
                                    order by t.created_at desc)
                     from cleaning_tempo_extra t left join cleaners c on c.id = t.cleaner_id
                    where t.created_at > now() - make_interval(days => greatest(1, least(p_dias, 365)))), '[]'::jsonb);
end $$;

revoke execute on function public._cleaning_tempo_extra_choca(uuid, integer) from public, anon, authenticated;
revoke execute on function public._cleaning_tempo_extra_json(cleaning_tempo_extra) from public, anon, authenticated;
revoke execute on function public._cleaning_tempo_extra_aplicar(uuid) from public, anon, authenticated;
revoke execute on function public._cleaning_cron_tempo_extra() from public, anon, authenticated;
revoke execute on function public.cleaning_tempo_extra_para_cobrar(uuid, uuid) from public, anon, authenticated;
revoke execute on function public.cleaning_tempo_extra_resultado(uuid, text, text, text, text) from public, anon, authenticated;
revoke execute on function public.cleaning_tempo_extra_estado(uuid) from public, anon;
revoke execute on function public.cleaning_tempo_extra_pedir(uuid, integer, text, text) from public, anon;
revoke execute on function public.cleaning_tempo_extra_responder(uuid, boolean) from public, anon;
revoke execute on function public.admin_cleaning_tempo_extra(integer) from public, anon;
grant execute on function public.cleaning_tempo_extra_estado(uuid) to authenticated;
grant execute on function public.cleaning_tempo_extra_pedir(uuid, integer, text, text) to authenticated;
grant execute on function public.cleaning_tempo_extra_responder(uuid, boolean) to authenticated;
grant execute on function public.admin_cleaning_tempo_extra(integer) to authenticated;
grant execute on function public.cleaning_tempo_extra_para_cobrar(uuid, uuid) to service_role;
grant execute on function public.cleaning_tempo_extra_resultado(uuid, text, text, text, text) to service_role;

-- Cron (aplicar à parte, depois de tudo acima):
--   select cron.schedule('cleaning-tempo-extra', '* * * * *', $$select public._cleaning_cron_tempo_extra()$$);
--
-- PROVAS (transação + ROLLBACK, reserva de teste in_progress, auth simulado):
--   pedir(+1 h, cash, 'k1') → 'pedido', responder_ate = +5 min; pedir de novo com 'k1' → o mesmo id
--   pedir(+2 h) com outro em curso → 'ja_ha_um_pedido_em_curso'; 3 h pagas + pedir 1 → 'maximo_de_horas'
--   responder(aceitar) com dinheiro → 'pago', reserva duration_min +60, tempo_extra_cents = 1200
--   chamar _cleaning_tempo_extra_aplicar duas vezes → a duração só sobe uma vez
--   outra limpeza da profissional logo a seguir → 'profissional_tem_outra_limpeza'
--   resultado('succeeded') duas vezes → aplica uma vez; pagar_ate passado → cron põe 'falhou'
--   reservas antigas: tempo_extra_cents = 0 em todas

-- Aplicado também na mesma migração:
select cron.schedule('cleaning-tempo-extra', '* * * * *', $cron$select public._cleaning_cron_tempo_extra()$cron$);
