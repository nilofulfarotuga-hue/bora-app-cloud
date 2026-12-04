-- PROPOSTA (por aplicar pela Claude.ai — esta sessão não escreve no Supabase).
-- Missão pedido-agendado-pronto-2026-12-03, adendo do Danilo (03/12/2026 21:16, voz):
--   "quando é pedido reservado, ex. para as 8, chega ao parceiro que é para as 8; não é para as
--    8, tem de falar antes, uns 10, 15 minutos antes, para entregar no horário que o cliente
--    marcou; ver o melhor jeito, tem que ter várias coisas".
-- O que faz (estilo Uber Eats / Glovo nos pedidos agendados):
--   1) _pedido_agendado_pronto_de(orders): a conta da hora de PRONTO a partir da linha do pedido
--      (a mesma de pedido_agendado_pronto_em, que passa a usá-la). Serve aos avisos que já têm a
--      linha (Telegram) e aos robôs.
--   2) B2b LEMBRETE À LOJA: na hora de começar a preparar (pronto − tempo de preparação da loja;
--      sem tempo, 20 min), push com o mesmo toque do pedido novo:
--      "Começa agora o pedido #X: ter PRONTO às 19:45 (entrega ao cliente 20:00)" (ou em inglês
--      para partner_lang = 'en'). Uma vez por pedido (tabela pedido_agendado_lembretes).
--      Cron a cada minuto. Interruptor e tempo por defeito em platform_settings (painel admin).
--   3) B2d Telegram ao Danilo (_alerta_txt_pedido): "Quando: ENCOMENDA — entrega ao cliente …
--      · ter PRONTO às 19:45".
--   4) B2d/B2e robôs: voz_pedidos_recentes (WhatsApp) e agent_get_order_full (suporte) passam a
--      dizer entrega_ao_cliente e pronto_na_loja; lição fixa para suporte, Amigo e WhatsApp;
--      conhecimento em assistant_knowledge (WhatsApp e Amigo).
-- Sem DROP/REVOKE/DELETE/TRUNCATE. Sem preços, comissões, Stripe nem tokens.
-- A hora de PRONTO no Telegram e nos robôs só aparece em restaurantes de comida (não farmácias/lojas/festas).
-- Depois de aplicar: renomear para <versão>_pedido_agendado_lembrete_loja_2026_12_03.sql.

-- ── 1) A conta a partir da linha do pedido ───────────────────────────────────
create or replace function public._pedido_agendado_pronto_de(o public.orders)
returns timestamptz
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  v_km numeric;
  v_margem integer;
begin
  if o.scheduled_for is null then return null; end if;
  -- 6) o que a loja prometeu manda
  if o.ready_at_promised is not null then return o.ready_at_promised; end if;
  begin
    v_km := nullif(o.distance_km, 0)::numeric;
    if v_km is null and o.pickup_lat is not null and o.dropoff_lat is not null then
      v_km := 1.3 * 2 * 6371 * asin(sqrt(
              power(sin(radians(o.dropoff_lat - o.pickup_lat) / 2), 2) +
              cos(radians(o.pickup_lat)) * cos(radians(o.dropoff_lat)) *
              power(sin(radians(o.dropoff_lng - o.pickup_lng) / 2), 2)));
    end if;
  exception when others then v_km := null;
  end;
  v_margem := coalesce((public.get_setting('pedido_agendado_pronto_margem_min') #>> '{}')::int, 10);
  return public._pedido_agendado_pronto_calc(o.scheduled_for, v_km, v_margem);
end
$$;
grant execute on function public._pedido_agendado_pronto_de(public.orders) to authenticated, service_role;

-- A função única passa a usar a conta da linha (mesmo resultado, mesma assinatura).
create or replace function public.pedido_agendado_pronto_em(p_order_id text)
returns timestamptz
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  o public.orders;
  v_uid uuid := auth.uid();
begin
  if coalesce(auth.role(), '') = 'anon' then return null; end if;
  select * into o from public.orders x where x.id = p_order_id;
  if o.id is null then return null; end if;

  -- Chamada pela app: só quem tem o pedido (cliente, loja, estafeta) ou o admin.
  if v_uid is not null and not (
       o.user_id::text = v_uid::text
       or o.assigned_driver_id = v_uid::text
       or exists (select 1 from public.restaurants r
                   where r.id = o.restaurant_id
                     and (r.user_::text = v_uid::text or r.user_id::text = v_uid::text))
       or public.is_admin()) then
    return null;
  end if;

  return public._pedido_agendado_pronto_de(o);
end
$$;

-- ── 2) Lembrete à loja na hora de começar a preparar ──────────────────────────
insert into public.platform_settings(key, value, description, category)
values
  ('pedido_agendado_lembrete_loja_ligado', 'true'::jsonb,
   'Pedido agendado de restaurante parceiro: avisar a loja (com toque) na hora de começar a preparar (03/12/2026).',
   'dispatch'),
  ('pedido_agendado_lembrete_preparo_padrao_min', '20'::jsonb,
   'Pedido agendado: minutos de preparação usados no lembrete quando a loja não deu tempo (03/12/2026).',
   'dispatch')
on conflict (key) do nothing;

create table if not exists public.pedido_agendado_lembretes (
  order_id       text primary key,
  restaurant_id  text,
  comecar_em     timestamptz,
  pronto_em      timestamptz,
  entrega_em     timestamptz,
  preparo_min    integer,
  titulo         text,
  texto          text,
  pedido_http_id bigint,
  enviado_em     timestamptz not null default now()
);
comment on table public.pedido_agendado_lembretes is
  'Lembrete "começa agora" enviado à loja nos pedidos agendados (um por pedido). Missão pedido-agendado-pronto-2026-12-03.';
alter table public.pedido_agendado_lembretes enable row level security;
create policy pedido_agendado_lembretes_admin_le on public.pedido_agendado_lembretes
  for select to authenticated using (public.is_admin());
create policy pedido_agendado_lembretes_loja_le on public.pedido_agendado_lembretes
  for select to authenticated using (exists (
    select 1 from public.restaurants r
     where r.id = pedido_agendado_lembretes.restaurant_id
       and (r.user_::text = auth.uid()::text or r.user_id::text = auth.uid()::text)));
grant select on public.pedido_agendado_lembretes to authenticated;

create or replace function public.pedido_agendado_lembrar_lojas()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $$
declare
  o public.orders;
  v_padrao integer;
  v_url text;
  v_key text;
  v_pronto timestamptz;
  v_prep integer;
  v_prep_loja integer;
  v_lang text;
  v_comecar timestamptz;
  v_cod text;
  v_tit text;
  v_corpo text;
  v_req bigint;
  v_n integer := 0;
begin
  -- Só o cron (sem sessão) ou o admin.
  if auth.uid() is not null and not public.is_admin() then
    raise exception 'forbidden';
  end if;
  if not coalesce((public.get_setting('pedido_agendado_lembrete_loja_ligado') #>> '{}')::boolean, true) then
    return 0;
  end if;
  v_padrao := greatest(coalesce((public.get_setting('pedido_agendado_lembrete_preparo_padrao_min') #>> '{}')::int, 20), 0);
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key';

  for o in
    select x.* from public.orders x
     where x.status = 'preparing'
       and coalesce(x.is_partner_store, false)
       and x.service_type = 'restaurant'
       and x.scheduled_for is not null
       and x.scheduled_for > now() - interval '1 hour'
       and x.scheduled_for < now() + interval '1 day'
       and not public._loja_nao_comida(x.restaurant_id)
       and not exists (select 1 from public.pedido_agendado_lembretes l where l.order_id = x.id)
  loop
    v_pronto := public._pedido_agendado_pronto_de(o);
    continue when v_pronto is null or now() >= v_pronto;
    select r.takeaway_default_prep_minutes, r.partner_lang into v_prep_loja, v_lang
      from public.restaurants r where r.id = o.restaurant_id;
    v_prep := coalesce(nullif(o.prep_time_minutes, 0), nullif(v_prep_loja, 0), v_padrao);
    v_comecar := v_pronto - make_interval(mins => v_prep);
    continue when now() < v_comecar;
    -- A loja aceitou já depois da hora de começar: está a fazer, não se lembra.
    continue when coalesce(o.accepted_at, o.status_updated_at, o.created_at) >= v_comecar;

    v_cod := upper(left(o.id, 6));
    if coalesce(v_lang, 'pt') = 'en' then
      v_tit := 'Time to start order #' || v_cod;
      v_corpo := 'Start order #' || v_cod || ' now: have it READY by '
                 || to_char(v_pronto at time zone 'Europe/Lisbon', 'HH24:MI')
                 || ' (delivery to customer ' || to_char(o.scheduled_for at time zone 'Europe/Lisbon', 'HH24:MI') || ')';
    else
      v_tit := 'Hora de começar o pedido #' || v_cod;
      v_corpo := 'Começa agora o pedido #' || v_cod || ': ter PRONTO às '
                 || to_char(v_pronto at time zone 'Europe/Lisbon', 'HH24:MI')
                 || ' (entrega ao cliente ' || to_char(o.scheduled_for at time zone 'Europe/Lisbon', 'HH24:MI') || ')';
    end if;

    insert into public.pedido_agendado_lembretes(order_id, restaurant_id, comecar_em, pronto_em,
                                                 entrega_em, preparo_min, titulo, texto)
    values (o.id, o.restaurant_id, v_comecar, v_pronto, o.scheduled_for, v_prep, v_tit, v_corpo)
    on conflict (order_id) do nothing;
    continue when not found;

    begin
      if v_url is not null and v_key is not null then
        select net.http_post(
          url := v_url || '/functions/v1/notify-partner',
          headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
          body := jsonb_build_object('restaurantId', o.restaurant_id, 'orderId', o.id,
                                     'kind', 'scheduled_prep_reminder',
                                     'customTitle', v_tit, 'customBody', v_corpo, 'items', v_corpo))
          into v_req;
        update public.pedido_agendado_lembretes set pedido_http_id = v_req where order_id = o.id;
      end if;
    exception when others then
      raise notice 'pedido_agendado_lembrar_lojas push %: %', o.id, sqlerrm;
    end;
    v_n := v_n + 1;
  end loop;
  return v_n;
end
$$;
grant execute on function public.pedido_agendado_lembrar_lojas() to service_role;

select cron.schedule('pedido-agendado-lembrete-loja', '* * * * *',
                     'select public.pedido_agendado_lembrar_lojas();');

-- ── 3) Telegram ao Danilo: as duas horas no aviso de pedido novo ─────────────
do $do$
declare
  v_def text;
  v_old text := $o$then 'ENCOMENDA para ' || public._alerta_quando(o.scheduled_for)$o$;
  v_new text := $n$then 'ENCOMENDA — entrega ao cliente ' || public._alerta_quando(o.scheduled_for)
                               || coalesce(case when o.service_type = 'restaurant' and not public._loja_nao_comida(o.restaurant_id)
                                                then ' · ter PRONTO às ' || to_char(public._pedido_agendado_pronto_de(o) at time zone 'Europe/Lisbon', 'HH24:MI') end, '')$n$;
begin
  v_def := pg_get_functiondef('public._alerta_txt_pedido(public.orders)'::regprocedure);
  if position(v_old in v_def) = 0 then
    raise exception '_alerta_txt_pedido mudou: não encontrei o texto da ENCOMENDA';
  end if;
  execute replace(v_def, v_old, v_new);
end
$do$;

-- ── 4) Robôs: o pedido diz as duas horas ─────────────────────────────────────
-- WhatsApp (voz-cerebro): voz_pedidos_recentes.
create or replace function public.voz_pedidos_recentes(p_tel text, p_user_id uuid default null::uuid)
returns jsonb
language sql
stable
security definer
set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(x order by x->>'criado_em' desc), '[]'::jsonb) from (
    select jsonb_build_object(
      'pedido', left(o.id::text, 8),
      'criado_em', to_char(o.created_at at time zone 'Europe/Lisbon', 'DD/MM HH24:MI'),
      'estado', o.status,
      'tipo', o.service_type,
      'loja', r.name,
      'total_eur', coalesce(o.customer_total, o.total),
      'tem_estafeta', o.assigned_driver_id is not null,
      'estafeta_nome', (select split_part(coalesce(d.name, ''), ' ', 1) from public.drivers d
                         where d.user_id::text = o.assigned_driver_id or d.id::text = o.assigned_driver_id limit 1),
      'nome_no_pedido', split_part(coalesce(o.customer_name, ''), ' ', 1),
      -- 03/12/2026: pedido agendado — hora marcada = chegada ao cliente; a loja tem pronto antes.
      'entrega_ao_cliente', case when o.scheduled_for is not null
                                 then to_char(o.scheduled_for at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') end,
      'pronto_na_loja', case when o.scheduled_for is not null and o.service_type = 'restaurant'
                                  and not public._loja_nao_comida(o.restaurant_id)
                             then to_char(public._pedido_agendado_pronto_de(o) at time zone 'Europe/Lisbon', 'HH24:MI') end
    ) x
    from public.orders o
    left join public.restaurants r on r.id = o.restaurant_id
    where o.created_at > now() - interval '14 days'
      and (public.voz_tel9(o.client_phone) = public.voz_tel9(p_tel)
           or (p_user_id is not null and o.user_id = p_user_id))
    order by o.created_at desc
    limit 5
  ) t
$function$;

-- Suporte (support-chatbot): agent_get_order_full → horas.entrega_ao_cliente e horas.pronto_na_loja.
do $do$
declare
  v_def text;
  v_old text := $o$'marcado_para', public._agent_hora(o.scheduled_for)),$o$;
  v_new text := $n$'marcado_para', public._agent_hora(o.scheduled_for),
      'entrega_ao_cliente', public._agent_hora(o.scheduled_for),
      'pronto_na_loja', CASE WHEN o.scheduled_for IS NOT NULL AND o.service_type = 'restaurant'
                                  AND NOT public._loja_nao_comida(o.restaurant_id)
                             THEN public._agent_hora(public.pedido_agendado_pronto_em(v_id)) END),$n$;
begin
  v_def := pg_get_functiondef('public.agent_get_order_full(text)'::regprocedure);
  if position(v_old in v_def) = 0 then
    raise exception 'agent_get_order_full mudou: não encontrei marcado_para';
  end if;
  execute replace(v_def, v_old, v_new);
end
$do$;

-- Lição fixa para os três robôs.
insert into public.licoes_robos(robo, errou, regra, origem, vezes, ativa)
select r.robo,
       'Não sabia o que quer dizer a hora de um pedido agendado (caso Boom! Burger 03/12/2026).',
       'Pedido agendado: a hora marcada é a hora de CHEGADA AO CLIENTE. A loja tem de o ter PRONTO antes: '
       || 'hora marcada menos a viagem loja-cliente menos 10 min (aos 5 min; ex.: marcado 20:00 a 2,7 km '
       || '-> pronto 19:45) e o estafeta é chamado 15 min antes do pronto. Se o pedido trouxer '
       || 'entrega_ao_cliente e pronto_na_loja, diz as duas horas.',
       'missao-pedido-agendado-pronto-2026-12-03', 10, true
  from (values ('suporte'), ('amigo'), ('whatsapp')) r(robo)
 where not exists (select 1 from public.licoes_robos l
                    where l.robo = r.robo and l.origem = 'missao-pedido-agendado-pronto-2026-12-03');

-- WhatsApp (voz-cerebro lê voz_licoes).
insert into public.voz_licoes(tipo, regra, motivo, estado, vezes, origem, canal)
select 'conhecimento',
       'Pedido agendado: a hora marcada é a CHEGADA AO CLIENTE; a loja tem pronto antes (hora marcada menos '
       || 'a viagem menos 10 min; ex.: 20:00 a 2,7 km -> pronto 19:45). Diz as duas horas (entrega_ao_cliente e '
       || 'pronto_na_loja) quando o cliente pergunta por um pedido agendado.',
       'Regra do Danilo 03/12/2026 (caso Boom! Burger #57D2CFDB).',
       'ativa', 10, 'admin', 'todos'
 where not exists (select 1 from public.voz_licoes where regra like 'Pedido agendado: a hora marcada é a CHEGADA AO CLIENTE%');

-- Conhecimento (WhatsApp e Amigo leem assistant_knowledge).
insert into public.assistant_knowledge(topic, title, content, active, sort_order)
select 'entrega', 'Pedido agendado: hora de entrega e hora de pronto',
       'Num pedido agendado, a hora que o cliente marca é a hora a que o pedido CHEGA a casa dele. '
       || 'A loja recebe as duas horas: "Entrega ao cliente às 20:00 · Ter PRONTO às 19:45". A hora de pronto é '
       || 'a hora marcada menos a viagem da loja até ao cliente (a 30 km/h, entre 3 e 60 min; 10 min se não se '
       || 'souber a distância) menos 10 min de margem, arredondada aos 5 minutos. O estafeta é chamado 15 minutos '
       || 'antes da hora de pronto e a loja recebe um lembrete com toque na hora de começar a preparar. '
       || 'Se a loja prometer outra hora de pronto, vale a da loja.',
       true, 50
 where not exists (select 1 from public.assistant_knowledge
                    where title = 'Pedido agendado: hora de entrega e hora de pronto');
