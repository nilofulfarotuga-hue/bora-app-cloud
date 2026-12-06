-- nota-90-2026-12-05, Bloco 1 (MB WAY): contas das falhas por dia e alerta ao admin.
-- So leitura de pedidos + aviso (caixa do painel e Telegram). Nao muda pedidos, valores nem pagamentos.
-- Reverter: select cron.unschedule('mbway-alerta-falhas'); drop function public.mbway_alerta_falhas();
--           drop function public.mbway_falhas_por_dia(int); delete from platform_settings where key like 'mbway_alerta_falha_%';

insert into public.platform_settings (key, value, description, category) values
  ('mbway_alerta_falha_ativo', 'true'::jsonb,
   'Liga o alerta (caixa do painel e Telegram) quando o MB WAY falha demais num dia.', 'pagamentos'),
  ('mbway_alerta_falha_pct', '15'::jsonb,
   'Percentagem de pagamentos MB WAY falhados num dia a partir da qual sai o alerta (padrao 15).', 'pagamentos'),
  ('mbway_alerta_falha_min_tentativas', '1'::jsonb,
   'Minimo de pagamentos MB WAY no dia para o alerta contar (padrao 1; subir quando houver mais volume).', 'pagamentos')
on conflict (key) do nothing;

create or replace function public.mbway_falhas_por_dia(p_dias int default 14)
returns table(dia date, tentativas int, pagas int, falhadas int, taxa_pct numeric, clientes_sem_pagar int)
language plpgsql stable security definer set search_path to 'public'
as $fn$
begin
  -- Guarda: admin pelo JWT, ou ligacao direta (cron / MCP). Nunca current_user (dentro de
  -- SECURITY DEFINER e sempre o dono).
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  return query
  with base as (
    select o.id, o.user_id, o.created_at,
           (o.created_at at time zone 'Europe/Lisbon')::date as d,
           (o.payment_status in ('paid','refunded')) as paga,
           (coalesce(o.cancel_reason, o.cancellation_reason) = 'payment_failed'
              and o.payment_status in ('failed','cancelled_no_charge')) as falhou
    from public.orders o
    where o.payment_method = 'mbway'
      and coalesce(o.is_test_order, false) = false
      and o.created_at >= (((now() at time zone 'Europe/Lisbon')::date - (greatest(coalesce(p_dias, 14), 1) - 1))::timestamp
                           at time zone 'Europe/Lisbon')
  ), sem as (
    -- Clientes que falharam nesse dia e nao voltaram a conseguir pagar (ou pedir em dinheiro) no mesmo dia.
    select b.d, count(distinct b.user_id)::int as n
    from base b
    where b.falhou and not exists (
      select 1 from public.orders o2
      where o2.user_id = b.user_id
        and coalesce(o2.is_test_order, false) = false
        and o2.created_at > b.created_at
        and (o2.created_at at time zone 'Europe/Lisbon')::date = b.d
        and (o2.payment_status in ('paid','refunded')
             or (o2.payment_method = 'cash' and o2.status <> 'cancelled')))
    group by b.d
  )
  select b.d,
         count(*)::int,
         (count(*) filter (where b.paga))::int,
         (count(*) filter (where b.falhou))::int,
         round(100.0 * count(*) filter (where b.falhou) / count(*), 1),
         coalesce(max(s.n), 0)::int
  from base b left join sem s on s.d = b.d
  group by b.d
  order by b.d desc;
end;
$fn$;

create or replace function public.mbway_alerta_falhas()
returns jsonb
language plpgsql security definer set search_path to 'public'
as $fn$
declare
  v_ativo boolean;
  v_pct numeric;
  v_min int;
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  r record;
  v_txt text;
begin
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;

  select coalesce((select lower(value #>> '{}') = 'true' from public.platform_settings where key = 'mbway_alerta_falha_ativo'), true) into v_ativo;
  if not v_ativo then
    return jsonb_build_object('enviado', false, 'motivo', 'desligado');
  end if;
  begin
    select coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'mbway_alerta_falha_pct'), 15) into v_pct;
    select coalesce((select (value #>> '{}')::int from public.platform_settings where key = 'mbway_alerta_falha_min_tentativas'), 1) into v_min;
  exception when others then
    -- Valor mal escrito no painel: vale o padrao e fica registado (nunca calar o erro).
    insert into public.notification_failures (user_id, kind, source, erro)
    values (null, 'mbway_alerta', 'mbway_alerta_falhas', 'definicao invalida: ' || sqlerrm);
    v_pct := 15; v_min := 1;
  end;

  select * into r from public.mbway_falhas_por_dia(1) f where f.dia = v_hoje;
  if not found or r.falhadas = 0 or r.tentativas < v_min or r.taxa_pct <= v_pct then
    return jsonb_build_object('enviado', false, 'motivo', 'abaixo_do_limite',
                              'tentativas', coalesce(r.tentativas, 0), 'falhadas', coalesce(r.falhadas, 0));
  end if;

  -- Um alerta por dia.
  if exists (select 1 from public.admin_notifications
             where event_type = 'mbway_falhas_dia' and entity_id = v_hoje::text) then
    return jsonb_build_object('enviado', false, 'motivo', 'ja_avisado_hoje');
  end if;

  v_txt := 'MB WAY com falhas hoje: ' || r.falhadas || ' de ' || r.tentativas
        || ' pagamentos falharam (' || replace(r.taxa_pct::text, '.', ',') || ' por cento; limite '
        || replace(v_pct::text, '.', ',') || '). '
        || case when r.clientes_sem_pagar = 0 then 'Todos os clientes acabaram por conseguir pagar.'
                when r.clientes_sem_pagar = 1 then '1 cliente ainda nao conseguiu pagar.'
                else r.clientes_sem_pagar || ' clientes ainda nao conseguiram pagar.' end;

  insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
  values ('mbway_falhas_dia',
          case when r.clientes_sem_pagar > 0 then 'high' else 'medium' end,
          'pagamentos', v_hoje::text, v_txt,
          jsonb_build_object('dia', v_hoje, 'tentativas', r.tentativas, 'pagas', r.pagas, 'falhadas', r.falhadas,
                             'taxa_pct', r.taxa_pct, 'clientes_sem_pagar', r.clientes_sem_pagar, 'limite_pct', v_pct),
          '/admin/mbway-falhas');
  perform public._telegram_admin(v_txt || ' Painel: Pagamentos, MB WAY falhas por dia.');
  return jsonb_build_object('enviado', true, 'texto', v_txt);
end;
$fn$;

revoke all on function public.mbway_falhas_por_dia(int) from public, anon;
revoke all on function public.mbway_alerta_falhas() from public, anon;
grant execute on function public.mbway_falhas_por_dia(int) to authenticated, service_role;
grant execute on function public.mbway_alerta_falhas() to service_role;

select cron.schedule('mbway-alerta-falhas', '*/30 * * * *', $$select public.mbway_alerta_falhas()$$);
