-- Ordem do Danilo (21/12/2026): o saco é do Jyosmi; o Bora paga-lhe 0,10 € por saco no acerto semanal.
insert into public.platform_settings (key, value, category, description, is_secret)
values ('partner_bag_payout_cents', '{"jyosmi-sushi-guarda": 10}'::jsonb, 'fees', 'Cêntimos que o Bora paga à loja parceira por cada saco (por id da loja)', false)
on conflict (key) do update set value = excluded.value, updated_at = now();

do $mig$
declare
  d text := pg_get_functiondef('public.compute_partner_weekly_settlement(text, timestamptz, boolean)'::regprocedure);
  marca text := '  -- 05/12/2026 cartão de fidelidade';
  bloco text := $b$  -- 21/12/2026 saco da loja (ordem do Danilo): X cêntimos por saco dos pedidos entregues, desde a semana de 21/12.
  SELECT v_embalagem + COALESCE(ROUND(SUM(COALESCE(o.bag_count, 0)
           * COALESCE((SELECT (s.value ->> p_partner_id)::numeric FROM public.platform_settings s WHERE s.key = 'partner_bag_payout_cents'), 0)) / 100.0, 2), 0)
    INTO v_embalagem
    FROM public.orders o
   WHERE o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= GREATEST(v_bounds.week_start, '2026-12-21 00:00:00+00'::timestamptz)
     AND o.delivered_at <= v_bounds.week_end;
$b$;
begin
  if position('partner_bag_payout_cents' in d) > 0 then return; end if;
  if position(marca in d) = 0 then raise exception 'marca nao encontrada'; end if;
  execute replace(d, marca, bloco || marca);
end
$mig$;