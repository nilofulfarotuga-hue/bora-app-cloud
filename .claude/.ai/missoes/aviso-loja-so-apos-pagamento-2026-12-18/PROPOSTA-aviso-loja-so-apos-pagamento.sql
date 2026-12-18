-- PROPOSTA (missao aviso-loja-so-apos-pagamento, 18/12/2026). Regra do Danilo:
-- a loja/restaurante so recebe o pedido no ecra, o push, o toque e a chamada telefonica DEPOIS de a Stripe
-- aprovar o pagamento. Antes disso nao toca para ninguem (nem a loja, nem o aviso do admin no Telegram).
-- Dinheiro continua como esta (nao espera pela Stripe).
-- Caso real: pedido ade6e5c0 da Jyosmi Sushi, MB WAY por aprovar (pending, Stripe requires_action). A loja foi avisada
-- de 5 em 5 s e tentou aceitar 12 vezes (PAYMENT_NOT_CONFIRMED, trigger orders_enforce_payment_before_preparing,
-- que FICA). O erro era o aviso sair antes do pagamento.
-- Nao mexe em precos, comissoes, Stripe, tokens nem no ritmo/limites dos avisos.
-- Backup das funcoes antigas: tabela bkp_fn_aviso_loja_20261218 (nome, def).
-- Destino quando aprovada: supabase/migrations/20261218223500_aviso_loja_so_apos_pagamento.sql

create table if not exists public.bkp_fn_aviso_loja_20261218 (
  nome text primary key,
  def text not null,
  criado_em timestamptz not null default now()
);
alter table public.bkp_fn_aviso_loja_20261218 enable row level security;

insert into public.bkp_fn_aviso_loja_20261218 (nome, def)
select p.proname, pg_get_functiondef(p.oid)
  from pg_proc p
 where p.pronamespace = 'public'::regnamespace
   and p.proname in ('partner_reavisar_pedidos_por_aceitar', 'notify_new_order_admin')
on conflict (nome) do nothing;

-- A regra num so sitio: a loja so pode ser avisada se o pedido e a dinheiro ou o pagamento esta confirmado (paid)
-- ou reservado no cartao (authorized). pending / processing / requires_action / failed / cancelled_* = nao.
create or replace function public._loja_pode_ser_avisada(o public.orders)
returns boolean
language sql
stable
security definer
set search_path to 'public'
as $$
  select lower(coalesce(o.payment_method, 'cash')) in ('cash', 'dinheiro')
      or lower(coalesce(o.payment_status, '')) in ('paid', 'authorized');
$$;
revoke all on function public._loja_pode_ser_avisada(public.orders) from public, anon, authenticated;
grant execute on function public._loja_pode_ser_avisada(public.orders) to service_role;

-- (1) Reaviso de 5 em 5 s: push e chamada so para pedidos que a loja ja pode ver (mesmo ritmo, mesmos limites).
create or replace function public.partner_reavisar_pedidos_por_aceitar()
returns integer
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_url text;
  v_key text;
  r record;
  n integer := 0;
begin
  select decrypted_secret into v_url from vault.decrypted_secrets where name = 'project_url';
  select decrypted_secret into v_key from vault.decrypted_secrets where name = 'service_role_key';
  if v_url is null or v_key is null then return 0; end if;

  -- 1) aviso no telemovel da loja de 5 em 5 s
  for r in
    select o.id, o.restaurant_id
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and o.created_at > now() - interval '15 minutes'
       and o.created_at < now() - interval '5 seconds'
       and (o.scheduled_for is null
            or exists (select 1 from loja_entrega_semanal c
                        where c.restaurant_id = o.restaurant_id and c.ligado))
       and exists (select 1 from partner_push_tokens p
                    where p.partner_id = coalesce(rs.user_, rs.user_id) and p.active)
       and not exists (select 1 from partner_order_alert_pings g
                        where g.order_id = o.id
                          and (g.last_ping_at > now() - interval '4 seconds' or g.pings >= 180))
     limit 20
  loop
    begin
      perform net.http_post(
        url := v_url || '/functions/v1/notify-partner',
        headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
        body := jsonb_build_object('restaurantId', r.restaurant_id, 'orderId', r.id, 'kind', 'new_order'),
        timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, pings, last_ping_at)
      values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set pings = partner_order_alert_pings.pings + 1, last_ping_at = now();
      n := n + 1;
    exception when others then
      raise notice 'partner_reavisar: %', sqlerrm;
    end;
  end loop;

  -- 2) chamada telefonica (lojas com alert_call_webhook_url): ao fim de 1 min, depois de 3 em 3 min, max. 4
  for r in
    select o.id, o.restaurant_id, rs.alert_call_webhook_url as hook
      from orders o
      join restaurants rs on rs.id = o.restaurant_id
     where o.status = 'created'
       and public._loja_pode_ser_avisada(o)
       and o.created_at > now() - interval '15 minutes'
       and o.created_at < now() - interval '60 seconds'
       and (o.scheduled_for is null
            or exists (select 1 from loja_entrega_semanal c
                        where c.restaurant_id = o.restaurant_id and c.ligado))
       and coalesce(rs.alert_call_webhook_url, '') <> ''
       and not exists (select 1 from partner_order_alert_pings g
                        where g.order_id = o.id
                          and (g.last_call_at > now() - interval '3 minutes' or g.calls >= 4))
     limit 5
  loop
    begin
      perform net.http_get(url := r.hook, timeout_milliseconds := 5000);
      insert into partner_order_alert_pings (order_id, restaurant_id, calls, last_call_at)
      values (r.id, r.restaurant_id, 1, now())
      on conflict (order_id) do update set calls = partner_order_alert_pings.calls + 1, last_call_at = now();
    exception when others then
      raise notice 'partner_chamada: %', sqlerrm;
    end;
  end loop;

  return n;
end $function$;

-- (3) Aviso do admin (push + Telegram "PEDIDO NOVO"): na criacao so se o pedido ja nasce a dinheiro ou pago; senao
-- espera pelo trigger novo abaixo, quando o pagamento confirma. Logica do order_by_phone intacta: o Telegram
-- continua suprimido para esses pedidos pagos por cartao/MB WAY (tem o aviso "PAGO" proprio).
create or replace function public.notify_new_order_admin()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_resumo text; v_total numeric; v_morada text; v_fim text; v_espera_pagamento boolean := false;
begin
  if coalesce(new.is_test_order, false) and public._e_pedido_demo_loja(new.id) then return new; end if;
  -- 18/12/2026: pedido por pagar (MB WAY/cartao pending, requires_action...) nao avisa ninguem; avisa quando pagar.
  if tg_op = 'INSERT' and not public._loja_pode_ser_avisada(new) then return new; end if;
  v_total := coalesce(new.final_total, new.price, 0);
  begin v_resumo := public._alerta_txt_pedido(new); exception when others then v_resumo := null; end;
  v_resumo := coalesce(v_resumo, '🛎️ PEDIDO NOVO · #' || left(new.id, 8));
  begin
    v_morada := public._alerta_morada(new);
    if v_morada is not null then
      v_fim := E'\n#' || left(new.id, 8);
      if right(v_resumo, length(v_fim)) = v_fim then
        v_resumo := left(v_resumo, length(v_resumo) - length(v_fim)) || E'\n' || v_morada || v_fim;
      else
        v_resumo := v_resumo || E'\n' || v_morada;
      end if;
    end if;
  exception when others then null;
  end;
  begin
    perform public.notify_admin_urgent_push('new_order', v_resumo, 'order', new.id,
      jsonb_build_object('order_id', new.id, 'restaurant_id', new.restaurant_id, 'total', v_total,
        'payment_method', new.payment_method, 'scheduled_for', new.scheduled_for, 'service_type', new.service_type,
        'order_type', new.order_type, 'client_name', new.customer_name, 'client_phone', new.client_phone), '/admin/orders');
  exception when others then raise notice 'notify_new_order_admin erro: %', sqlerrm; end;
  begin
    select coalesce(r.order_by_phone, false)
           and lower(coalesce(new.payment_method, '')) in ('card', 'mbway')
           and (tg_op = 'UPDATE' or coalesce(new.payment_status, '') <> 'paid')
      into v_espera_pagamento
      from public.restaurants r where r.id = new.restaurant_id;
    if not coalesce(v_espera_pagamento, false) then
      perform public._telegram_admin(left(v_resumo, 4000));
    end if;
  exception when others then raise notice 'notify_new_order_admin telegram direto erro: %', sqlerrm; end;
  return new;
end
$function$;

-- (3b) O mesmo aviso, uma vez por pedido, quando o pagamento confirma (pending -> paid/authorized).
-- Pedidos a dinheiro nunca passam aqui (ja avisaram na criacao); pedidos que nasceram pagos tambem nao.
create or replace trigger trg_notify_order_paid_admin
  after update of payment_status on public.orders
  for each row
  when (lower(coalesce(new.payment_status, '')) in ('paid', 'authorized')
        and lower(coalesce(old.payment_status, '')) not in ('paid', 'authorized')
        and lower(coalesce(new.payment_method, 'cash')) not in ('cash', 'dinheiro')
        and coalesce(new.status, '') not in ('cancelled', 'rejected'))
  execute function public.notify_new_order_admin();
