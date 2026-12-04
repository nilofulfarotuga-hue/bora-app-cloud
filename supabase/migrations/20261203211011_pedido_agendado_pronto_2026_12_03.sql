-- Missão pedido-agendado-pronto-2026-12-03 (regra autorizada pelo Danilo a 03/12/2026 15:59).
-- Caso real: Boom! Burger, pedido #57D2CFDB marcado para as 20:00 — a loja não sabia se era a
-- hora de chegar ao cliente ou a hora de ter pronto.
--
-- Regra:
--   1) A hora marcada (scheduled_for) é a hora de CHEGADA AO CLIENTE.
--   2) PRONTO NA LOJA = hora marcada − viagem loja→cliente − margem (10 min),
--      arredondado aos 5 min mais próximos. A viagem usa a conta de
--      _encomenda_telefone_chama_as: distance_km/30*60, mínimo 3, máximo 60; 10 min sem distância.
--      Aplicada em produção a 03/12/2026 21:10 (versão 20261203211011) pela Claude.ai.
--      Nota: km/30.0*60 sobe 1 min em distâncias "redondas" (2,0 km dá 5 em vez de 4);
--      corrigido em 20261203212629_pedido_agendado_pronto_conta_exata_2026_12_03.sql.
--   3) CHAMAR O ESTAFETA = 15 min antes da hora de pronto.
--   6) Se a loja prometeu ready_at_promised, esse valor manda.
--
-- Só o ramo de pedidos AGENDADOS de restaurante parceiro (comida) muda no chamador.
-- Ficam iguais: farmácias/lojas não-comida (ready_at_promised), pedidos sem hora marcada,
-- encomendas por telefone, dispatch_antecedencia_agendado_minutos (usado também em
-- _agendado_minutos_antes) e encomenda_telefone_agendado_margem_min (_encomenda_telefone_chama_as).
-- Sem DROP/REVOKE/DELETE.

-- ── Settings novos (só para este caminho) ─────────────────────────────────
insert into public.platform_settings(key, value, description, category)
values
  ('dispatch_antecedencia_pronto_agendado_minutos', '15'::jsonb,
   'Pedido agendado de restaurante parceiro: minutos antes da hora de PRONTO em que o estafeta é chamado (03/12/2026).',
   'dispatch'),
  ('pedido_agendado_pronto_margem_min', '10'::jsonb,
   'Pedido agendado de restaurante parceiro: margem em minutos entre ter pronto e a viagem até ao cliente (03/12/2026).',
   'dispatch')
on conflict (key) do nothing;

-- ── A conta pura (sem ler tabelas): serve para provar por SELECT ──────────
create or replace function public._pedido_agendado_pronto_calc(
  p_scheduled_for timestamptz,
  p_distance_km numeric,
  p_margem_min integer
) returns timestamptz
language sql
immutable
set search_path to ''
as $$
  select case when p_scheduled_for is null then null else
    to_timestamp(round(extract(epoch from (
      p_scheduled_for - make_interval(mins =>
        (case when p_distance_km is null or p_distance_km <= 0 then 10
              else least(greatest(ceil(p_distance_km / 30.0 * 60)::int, 3), 60) end)
        + greatest(coalesce(p_margem_min, 10), 0))
    )) / 300) * 300)
  end
$$;

-- ── A função única: hora de PRONTO de um pedido agendado ──────────────────
-- Usada pelo chamador do estafeta (partner_auto_dispatch_ready_orders), pela app do
-- parceiro e pelo painel admin. Devolve null quando o pedido não tem hora marcada.
create or replace function public.pedido_agendado_pronto_em(p_order_id text)
returns timestamptz
language plpgsql
stable
security definer
set search_path to 'public'
as $$
declare
  o record;
  v_uid uuid := auth.uid();
  v_km numeric;
  v_margem integer;
begin
  if coalesce(auth.role(), '') = 'anon' then return null; end if;

  select x.id, x.scheduled_for, x.ready_at_promised, x.distance_km, x.pickup_lat, x.pickup_lng,
         x.dropoff_lat, x.dropoff_lng, x.user_id, x.assigned_driver_id, x.restaurant_id
    into o from public.orders x where x.id = p_order_id;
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

grant execute on function public.pedido_agendado_pronto_em(text) to authenticated, service_role;
grant execute on function public._pedido_agendado_pronto_calc(timestamptz, numeric, integer) to authenticated, service_role;

-- ── Chamador do estafeta: só o ramo "agendado de restaurante parceiro (comida)" muda ──
create or replace function public.partner_auto_dispatch_ready_orders()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
DECLARE
  v_min     integer;
  v_ant     integer;
  v_ant_ag  integer;
  v_ant_pr  integer;
  v_order   record;
BEGIN
  SELECT (value::text)::integer INTO v_min
    FROM public.platform_settings
   WHERE key = 'partner_auto_dispatch_after_minutes';
  v_min := COALESCE(v_min, 5);
  IF v_min <= 0 THEN RETURN; END IF;

  SELECT (value::text)::integer INTO v_ant
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_minutos';
  v_ant := GREATEST(COALESCE(v_ant, 8), 0);
  SELECT (value::text)::integer INTO v_ant_ag
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_agendado_minutos';
  v_ant_ag := GREATEST(COALESCE(v_ant_ag, 30), 0);
  -- 03/12/2026: agendado de restaurante parceiro chama 15 min antes da hora de PRONTO.
  SELECT (value::text)::integer INTO v_ant_pr
    FROM public.platform_settings WHERE key = 'dispatch_antecedencia_pronto_agendado_minutos';
  v_ant_pr := GREATEST(COALESCE(v_ant_pr, 15), 0);

  FOR v_order IN
    SELECT id
      FROM public.orders
     WHERE status = 'preparing'
       AND COALESCE(is_partner_store, false)
       AND service_type = 'restaurant'
       AND assigned_driver_id IS NULL
       AND driver_id IS NULL
       AND (COALESCE(payment_method, 'cash') = 'cash' OR payment_status = 'paid')
       AND now() >= CASE
             -- 17/11: loja que não é de comida prometeu "pronto em" (até 14 dias):
             -- chama com a antecedência de sempre (8 min). Restaurantes não entram aqui.
             WHEN ready_at_promised IS NOT NULL
                  AND (scheduled_for IS NULL OR ready_at_promised > scheduled_for)
                  AND public._loja_nao_comida(restaurant_id)
               THEN ready_at_promised - make_interval(mins => v_ant)
             -- 03/12/2026: agendado de restaurante (comida): hora de pronto
             -- (pedido_agendado_pronto_em) menos 15 min.
             WHEN scheduled_for IS NOT NULL
                  AND NOT public._loja_nao_comida(restaurant_id)
               THEN COALESCE(public.pedido_agendado_pronto_em(id), scheduled_for)
                    - make_interval(mins => v_ant_pr)
             WHEN scheduled_for IS NOT NULL
               THEN scheduled_for - make_interval(mins => v_ant_ag)
             WHEN prep_time_minutes IS NOT NULL
               THEN COALESCE(accepted_at, status_updated_at)
                    + make_interval(mins => GREATEST(0, prep_time_minutes - v_ant))
             ELSE COALESCE(accepted_at, status_updated_at) + make_interval(mins => v_min)
           END
     ORDER BY COALESCE(accepted_at, status_updated_at)
     LIMIT 50
     FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM set_config('app.order_transition_source',
                         'partner_auto_dispatch_ready_orders', true);
      UPDATE public.orders SET status = 'callingDriver'
       WHERE id = v_order.id AND status = 'preparing';
    EXCEPTION WHEN OTHERS THEN
      INSERT INTO public.order_lifecycle_errors(
        order_id, component, error_message
      ) VALUES (
        v_order.id, 'partner_auto_dispatch_ready_orders', SQLERRM
      );
    END;
  END LOOP;
END;
$function$;
