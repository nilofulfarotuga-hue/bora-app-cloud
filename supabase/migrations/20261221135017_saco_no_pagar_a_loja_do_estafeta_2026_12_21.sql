
-- Ordem do Danilo 21/12: o saco (0,10 €) entra no que o estafeta paga à loja parceira; 1 por defeito, pode pôr mais.
create or replace function public._saco_loja_cents(p_restaurant_id text, p_sacos integer)
returns integer language sql stable security definer set search_path to 'public' as $f$
  select coalesce(p_sacos,0) * coalesce((select (s.value ->> p_restaurant_id)::numeric
    from public.platform_settings s where s.key = 'partner_bag_payout_cents'), 0)::int
$f$;

do $m$
declare d text; n text;
begin
  d := pg_get_functiondef('public._orders_loja_pagamento()'::regprocedure);
  n := replace(d, 'THEN COALESCE(public.partner_store_share(COALESCE(NEW.subtotal, 0)::numeric, NEW.restaurant_id::text), 0)',
    'THEN COALESCE(public.partner_store_share(COALESCE(NEW.subtotal, 0)::numeric, NEW.restaurant_id::text), 0)
                                      + public._saco_loja_cents(NEW.restaurant_id::text, NEW.bag_count) / 100.0');
  if n = d then raise exception 'gatilho: marcador do valor nao encontrado'; end if;
  d := n;
  n := replace(d, 'IS DISTINCT FROM OLD.user_id))', 'IS DISTINCT FROM OLD.user_id
        OR NEW.bag_count             IS DISTINCT FROM OLD.bag_count))');
  if n = d then raise exception 'gatilho: marcador da condicao nao encontrado'; end if;
  execute n;

  select pg_get_functiondef(oid) into d from pg_proc where proname='extrato_parceiro' and pronamespace='public'::regnamespace;
  n := replace(d, 'AS taxas_cents,', '- CASE WHEN o.delivered_at >= ''2026-12-21 00:00:00+00'' THEN public._saco_loja_cents(o.restaurant_id::text, o.bag_count) ELSE 0 END AS taxas_cents,');
  if n = d then raise exception 'extrato: taxas nao encontrado'; end if;
  d := n;
  n := replace(d, 'ELSE 0 END AS embalagem_cents,', 'ELSE 0 END + CASE WHEN o.delivered_at >= ''2026-12-21 00:00:00+00'' THEN public._saco_loja_cents(o.restaurant_id::text, o.bag_count) ELSE 0 END AS embalagem_cents,');
  if n = d then raise exception 'extrato: embalagem nao encontrado'; end if;
  execute n;
end $m$;

create or replace function public.estafeta_sacos_loja(p_order_id text, p_sacos integer default null)
returns jsonb language plpgsql security definer set search_path to 'public' as $f$
declare v_uid uuid := auth.uid(); o record;
begin
  if v_uid is null then return jsonb_build_object('ok', false, 'error', 'UNAUTHENTICATED'); end if;
  select id, assigned_driver_id, status, service_type, is_partner_store, restaurant_id, bag_count
    into o from public.orders where id = p_order_id for update;
  if not found then return jsonb_build_object('ok', false, 'error', 'ORDER_NOT_FOUND'); end if;
  if not (public._estafeta_atribuido(o.assigned_driver_id, v_uid) or public.is_admin()) then
    return jsonb_build_object('ok', false, 'error', 'NOT_ASSIGNED_DRIVER');
  end if;
  if o.service_type is distinct from 'restaurant' or not coalesce(o.is_partner_store, false)
     or public._saco_loja_cents(o.restaurant_id::text, 1) = 0 then
    return jsonb_build_object('ok', true, 'aplica', false);
  end if;
  if p_sacos is not null then
    if o.status in ('pickedUp','onTheWay','delivered','cancelled','rejected') then
      return jsonb_build_object('ok', false, 'error', 'ORDER_ALREADY_PICKED_UP');
    end if;
    if p_sacos < 1 or p_sacos > 5 then return jsonb_build_object('ok', false, 'error', 'INVALID_BAG_COUNT'); end if;
    update public.orders set bag_count = p_sacos where id = p_order_id;
  end if;
  return (select jsonb_build_object('ok', true, 'aplica', true, 'sacos', x.bag_count,
            'saco_cents', public._saco_loja_cents(x.restaurant_id::text, 1),
            'loja_pagar_cents', round(coalesce(x.loja_pagar_valor,0)*100)::int,
            'loja_pagamento_estado', x.loja_pagamento_estado)
          from public.orders x where x.id = p_order_id);
end $f$;
revoke all on function public.estafeta_sacos_loja(text, integer) from public, anon;
grant execute on function public.estafeta_sacos_loja(text, integer) to authenticated;
revoke all on function public._saco_loja_cents(text, integer) from public, anon, authenticated;
