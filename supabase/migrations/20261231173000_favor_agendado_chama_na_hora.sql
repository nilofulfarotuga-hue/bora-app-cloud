-- Missão favor-agendado-2026-12-31, etapa 2: resposta 45157 do e2e_log.
--
-- Regra do Danilo (31/12/2026): "quando for agendado é só para chamar no horário
-- agendado". No Favor, a hora é a abertura da janela: 15:30–16:00 chama às 15:30.
--
-- 1) _agendado_minutos_antes: no Favor devolve 0. Quem a usa (_orders_agendado_retem e
--    agendados_nao_parceiros_despachar) compara now() com a hora marcada menos estes
--    minutos, por isso o Favor fica parado até à hora e chama no minuto seguinte.
--    Restaurantes e lojas ficam exatamente como estavam.
-- 2) favor_lembretes_tick: passa a olhar também para os Favores agendados e conta o
--    prazo desde a hora marcada. Antes da hora a idade é negativa e nada é enviado.
--    Favor sem hora marcada: igual (conta desde created_at).
--
-- Só muda o corpo; as permissões ficam (só postgres e service_role). Corpo de partida,
-- lido em produção a 31/12/2026 17:19 UTC, md5(prosrc):
--   _agendado_minutos_antes  8ffb21f4227168133202227ece176f33
--   favor_lembretes_tick     0f71b221751312e2c782aae7908c34eb
-- Prova: supabase/tests/favor_agendado_chama_na_hora.sql (begin … rollback).

CREATE OR REPLACE FUNCTION public._agendado_minutos_antes(p_order_id text)
 RETURNS integer
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare
  o record;
  r record;
  v_teto integer;
  v_km numeric;
  v_estrada integer;
  v_motorista integer;
  v_km_viagem numeric;
  v_viagem integer;
begin
  select pickup_lat, pickup_lng, dropoff_lat, dropoff_lng, distance_km, restaurant_id, service_type
    into o from public.orders where id = p_order_id;
  -- Favor agendado: chama à hora marcada, nunca antes (Danilo, 31/12/2026).
  if o.service_type = 'errand' then
    return 0;
  end if;
  select (value #>> '{}')::integer into v_teto
    from public.platform_settings where key = 'dispatch_antecedencia_agendado_minutos';
  v_teto := greatest(coalesce(v_teto, 30), 10);

  if o.pickup_lat is not null and o.pickup_lng is not null then
    select min(2 * 6371 * asin(sqrt(
             power(sin(radians(d.lat - o.pickup_lat) / 2), 2) +
             cos(radians(o.pickup_lat)) * cos(radians(d.lat)) *
             power(sin(radians(d.lng - o.pickup_lng) / 2), 2))))
      into v_km
      from public.drivers d
     where d.is_online and d.approval_status = 'approved' and d.deleted_at is null
       and d.lat is not null and d.lng is not null
       and coalesce(d.vehicle_type, '') <> 'carro_passageiros';
  end if;
  v_estrada := case when v_km is null then 10 else ceil(v_km * 1.3 / 25.0 * 60)::integer end;
  v_motorista := least(greatest(v_estrada + 5, 10), v_teto);

  begin
    v_km_viagem := nullif(o.distance_km, 0)::numeric;
    if v_km_viagem is null and o.pickup_lat is not null and o.dropoff_lat is not null then
      v_km_viagem := 1.3 * 2 * 6371 * asin(sqrt(
             power(sin(radians(o.dropoff_lat - o.pickup_lat) / 2), 2) +
             cos(radians(o.pickup_lat)) * cos(radians(o.dropoff_lat)) *
             power(sin(radians(o.dropoff_lng - o.pickup_lng) / 2), 2)));
    end if;
  exception when others then v_km_viagem := null;
  end;
  v_viagem := case when v_km_viagem is null then 10
                   else least(greatest(ceil(v_km_viagem / 30.0 * 60)::integer, 3), 60) end;

  if o.restaurant_id is not null then
    select coalesce(order_by_phone, false) as por_tel, coalesce(is_partner, false) as parceiro,
           phone_prep_minutes
      into r from public.restaurants where id = o.restaurant_id;
    if found and r.por_tel and not r.parceiro then
      return least(coalesce(r.phone_prep_minutes, 20), 60) + v_viagem;
    end if;
  end if;

  return v_motorista + v_viagem;
end
$function$;

CREATE OR REPLACE FUNCTION public.favor_lembretes_tick()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  o        record;
  v_n      int := 0;
  v_sla    int;
  v_lem    int;
  v_adm    int;
  v_idade  numeric;
  v_falta  int;
  v_nome   text;
  v_est    text;
  v_desc   text;
  v_ref    text;
begin
  for o in
    select x.id, coalesce(x.scheduled_for, x.created_at) as conta_desde, x.status, x.assigned_driver_id, x.customer_name,
           x.errand_description, x.errand_location,
           coalesce(x.errand_speed, 'normal') = 'express' as rapido
      from public.orders x
     where x.service_type = 'errand'
       and x.status not in ('delivered', 'cancelled', 'rejected')
       and coalesce(x.is_test_order, false) = false
       and coalesce(x.scheduled_for, x.created_at) > now() - interval '6 hours'
  loop
    begin
      if public._e_pedido_demo_loja(o.id) then continue; end if;
      v_sla := coalesce((public.get_setting(case when o.rapido then 'errand_sla_express_minutes' else 'errand_sla_normal_minutes' end) #>> '{}')::int,
                        case when o.rapido then 60 else 180 end);
      v_lem := coalesce((public.get_setting(case when o.rapido then 'favor_rapido_lembrete_estafeta_minutos' else 'favor_lembrete_estafeta_minutos' end) #>> '{}')::int,
                        case when o.rapido then 40 else 120 end);
      v_adm := coalesce((public.get_setting(case when o.rapido then 'favor_rapido_aviso_admin_minutos' else 'favor_aviso_admin_minutos' end) #>> '{}')::int,
                        case when o.rapido then 50 else 150 end);
      v_idade := extract(epoch from (now() - o.conta_desde)) / 60.0;
      v_falta := greatest(0, ceil(v_sla - v_idade))::int;
      v_nome  := coalesce(nullif(split_part(btrim(coalesce(o.customer_name, '')), ' ', 1), ''), 'cliente');
      v_desc  := left(coalesce(nullif(btrim(o.errand_description), ''), 'Favor'), 60);
      v_ref   := upper(left(replace(o.id, '-', ''), 6));

      -- 1) Lembrete ao estafeta (só se já há estafeta com o Favor)
      if v_idade >= v_lem and o.assigned_driver_id is not null
         and o.status in ('driverAccepted', 'pickedUp', 'onTheWay') then
        insert into public.favor_lembretes_enviados (order_id, tipo) values (o.id, 'estafeta')
          on conflict do nothing;
        if found then
          perform public._notify_driver_assigned_http(
            o.assigned_driver_id, o.id, 'favor_lembrete',
            '⏰ Favor: faltam ' || v_falta || ' min',
            'O Favor de ' || v_nome || ' (' || v_desc || ') tem de ser entregue nos próximos '
              || v_falta || ' min.');
          v_n := v_n + 1;
        end if;
      end if;

      -- 2) Aviso ao Danilo (push do admin + Telegram), com ou sem estafeta
      if v_idade >= v_adm then
        insert into public.favor_lembretes_enviados (order_id, tipo) values (o.id, 'admin')
          on conflict do nothing;
        if found then
          select d.name into v_est from public.drivers d
           where o.assigned_driver_id is not null
             and (d.user_id::text = o.assigned_driver_id or d.id::text = o.assigned_driver_id)
           limit 1;
          perform public.notify_admin_urgent_push(
            'favor_prazo',
            '⏰ Favor quase fora do prazo' || E'\n'
              || coalesce(o.customer_name, 'Cliente') || ' · ' || v_desc
              || coalesce(' · ' || nullif(o.errand_location, ''), '') || E'\n'
              || 'Faltam ' || v_falta || ' min · '
              || case when o.assigned_driver_id is null then 'SEM estafeta'
                      else 'Estafeta: ' || coalesce(v_est, 'atribuído') end
              || ' · #' || v_ref,
            'order', o.id,
            jsonb_build_object('push_ref', 'favor_prazo_' || o.id, 'faltam_min', v_falta),
            '/admin/orders/' || o.id);
          v_n := v_n + 1;
        end if;
      end if;
    exception when others then
      raise warning 'favor_lembretes_tick(%): %', o.id, sqlerrm;
    end;
  end loop;
  return v_n;
end;
$function$;
