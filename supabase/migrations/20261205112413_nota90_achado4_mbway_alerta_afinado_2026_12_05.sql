-- nota-90-2026-12-05, achado-4 (revisão do Bloco 1): afinar o alerta de falhas do MB WAY.
-- Só leitura de pedidos + aviso (caixa do painel e Telegram). Não muda pedidos, valores nem pagamentos.
--  (a) com 1 a 9 MB WAY por dia, "mínimo 1 tentativa" fazia do limite de 15% um "houve uma falha".
--      Agora avisa com 3 ou mais pagamentos no dia acima do limite, ou com 2 falhas ou mais.
--  (b) um aviso por dia calava o resto do dia. Agora volta a avisar quando as falhas dobram
--      ou quando passa a haver cliente que não conseguiu pagar.
--  (c) falha às 23:45 nunca avisava: a primeira corrida do dia olha também para ontem.
--  (d) textos com acentos (o Danilo ouve-os em voz).
--  (e) grant a service_role que a guarda recusava: retirado.
--  (f) pedido pago depois de a janela fechar e devolvido contava como pago: conta como falha.
-- Reverter: aplicar de novo as funções das migrações 20261205104847 e 20261205104937.

update public.platform_settings
   set value = '3'::jsonb,
       description = 'Mínimo de pagamentos MB WAY no dia para a percentagem contar (padrão 3). Com 2 falhas ou mais o alerta sai sempre.'
 where key = 'mbway_alerta_falha_min_tentativas';
update public.platform_settings
   set description = 'Percentagem de pagamentos MB WAY falhados num dia a partir da qual sai o alerta (padrão 15).'
 where key = 'mbway_alerta_falha_pct';

create or replace function public.mbway_falhas_por_dia(p_dias int default 14)
returns table(dia date, tentativas int, pagas int, falhadas int, taxa_pct numeric, clientes_sem_pagar int)
language plpgsql stable security definer set search_path to 'public'
as $fn$
begin
  -- Guarda: admin pelo JWT, ou ligação direta (cron / MCP). Nunca current_user (dentro de
  -- SECURITY DEFINER é sempre o dono).
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  return query
  with base as (
    select o.id, o.user_id, o.created_at,
           (o.created_at at time zone 'Europe/Lisbon')::date as d,
           (coalesce(o.cancel_reason, o.cancellation_reason, '') = 'payment_failed'
              and o.payment_status in ('failed','cancelled_no_charge','refunded')) as falhou,
           o.payment_status
    from public.orders o
    where o.payment_method = 'mbway'
      and coalesce(o.is_test_order, false) = false
      and o.created_at >= (((now() at time zone 'Europe/Lisbon')::date - (greatest(coalesce(p_dias, 14), 1) - 1))::timestamp
                           at time zone 'Europe/Lisbon')
  ), sem as (
    -- Clientes que falharam nesse dia e não voltaram a conseguir pagar (ou pedir em dinheiro) no mesmo dia.
    select b.d, count(distinct b.user_id)::int as n
    from base b
    where b.falhou and not exists (
      select 1 from public.orders o2
      where o2.user_id = b.user_id
        and coalesce(o2.is_test_order, false) = false
        and o2.created_at > b.created_at
        and (o2.created_at at time zone 'Europe/Lisbon')::date = b.d
        and ((o2.payment_status in ('paid','refunded')
              and coalesce(o2.cancel_reason, o2.cancellation_reason, '') <> 'payment_failed')
             or (o2.payment_method = 'cash' and o2.status <> 'cancelled')))
    group by b.d
  )
  select b.d,
         count(*)::int,
         (count(*) filter (where not b.falhou and b.payment_status in ('paid','refunded')))::int,
         (count(*) filter (where b.falhou))::int,
         round(100.0 * count(*) filter (where b.falhou) / count(*), 1),
         coalesce(max(s.n), 0)::int
  from base b left join sem s on s.d = b.d
  group by b.d
  order by b.d desc;
end;
$fn$;

create or replace function public.mbway_alerta_falhas(p_dia date default null)
returns jsonb
language plpgsql security definer set search_path to 'public'
as $fn$
declare
  v_ativo boolean;
  v_pct numeric;
  v_min int;
  v_agora timestamp := now() at time zone 'Europe/Lisbon';
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_dia date;
  r record;
  v_txt text;
  v_quando text;
  v_ant jsonb;
  v_ontem jsonb;
begin
  -- Guarda: admin pelo JWT, ou ligação direta (cron / MCP). Nunca current_user.
  if not (coalesce(public.is_admin(), false) or session_user = 'postgres') then
    raise exception 'so_admin' using errcode = '42501';
  end if;
  v_dia := coalesce(p_dia, v_hoje);
  if v_dia > v_hoje or v_dia < v_hoje - 60 then
    return jsonb_build_object('enviado', false, 'motivo', 'dia_fora_do_intervalo');
  end if;

  select coalesce((select lower(value #>> '{}') = 'true' from public.platform_settings where key = 'mbway_alerta_falha_ativo'), true) into v_ativo;
  if not v_ativo then
    return jsonb_build_object('enviado', false, 'motivo', 'desligado');
  end if;

  -- Corrida sem dia (o cron) na primeira meia hora: fecha também as contas de ontem, senão uma
  -- falha às 23:45 nunca chegava a ninguém.
  if p_dia is null and extract(hour from v_agora) = 0 and extract(minute from v_agora) < 35 then
    v_ontem := public.mbway_alerta_falhas(v_hoje - 1);
  end if;

  begin
    select coalesce((select (value #>> '{}')::numeric from public.platform_settings where key = 'mbway_alerta_falha_pct'), 15) into v_pct;
    select coalesce((select (value #>> '{}')::int from public.platform_settings where key = 'mbway_alerta_falha_min_tentativas'), 3) into v_min;
  exception when others then
    -- Valor mal escrito no painel: vale o padrão e fica registado (nunca calar o erro).
    insert into public.notification_failures (user_id, kind, source, erro)
    values (null, 'mbway_alerta', 'mbway_alerta_falhas', 'definicao invalida: ' || sqlerrm);
    v_pct := 15; v_min := 3;
  end;

  select * into r from public.mbway_falhas_por_dia((v_hoje - v_dia) + 1) f where f.dia = v_dia;
  if not found or r.falhadas = 0
     or not ((r.tentativas >= v_min and r.taxa_pct > v_pct) or r.falhadas >= 2) then
    return jsonb_build_object('enviado', false, 'motivo', 'abaixo_do_limite', 'dia', v_dia,
                              'tentativas', coalesce(r.tentativas, 0), 'falhadas', coalesce(r.falhadas, 0),
                              'ontem', v_ontem);
  end if;

  -- Já avisou deste dia? Só volta a avisar se o dia piorou: as falhas dobraram, ou passou a haver
  -- cliente que não conseguiu pagar.
  select n.payload into v_ant
    from public.admin_notifications n
   where n.event_type = 'mbway_falhas_dia' and n.entity_id = v_dia::text
   order by n.created_at desc limit 1;
  if v_ant is not null
     and r.falhadas < 2 * greatest(coalesce((v_ant ->> 'falhadas')::int, 1), 1)
     and not (coalesce((v_ant ->> 'clientes_sem_pagar')::int, 0) = 0 and r.clientes_sem_pagar > 0) then
    return jsonb_build_object('enviado', false, 'motivo', 'ja_avisado', 'dia', v_dia, 'ontem', v_ontem);
  end if;

  v_quando := case when v_dia = v_hoje then 'hoje' else 'em ' || to_char(v_dia, 'DD/MM') end;
  v_txt := case when v_ant is null then 'MB WAY com falhas ' else 'MB WAY a piorar ' end
        || v_quando || ': ' || r.falhadas || ' de ' || r.tentativas
        || ' pagamentos falharam (' || replace(r.taxa_pct::text, '.', ',') || ' por cento; limite '
        || replace(v_pct::text, '.', ',') || '). '
        || case when r.clientes_sem_pagar = 0 then 'Todos os clientes acabaram por conseguir pagar.'
                when r.clientes_sem_pagar = 1 then '1 cliente ainda não conseguiu pagar.'
                else r.clientes_sem_pagar || ' clientes ainda não conseguiram pagar.' end;

  insert into public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload, deep_link)
  values ('mbway_falhas_dia',
          case when r.clientes_sem_pagar > 0 then 'high' else 'medium' end,
          'pagamentos', v_dia::text, v_txt,
          jsonb_build_object('dia', v_dia, 'tentativas', r.tentativas, 'pagas', r.pagas, 'falhadas', r.falhadas,
                             'taxa_pct', r.taxa_pct, 'clientes_sem_pagar', r.clientes_sem_pagar, 'limite_pct', v_pct),
          '/admin/mbway-falhas');
  perform public._telegram_admin(v_txt || ' Painel: Pagamentos, MB WAY falhas por dia.');
  return jsonb_build_object('enviado', true, 'dia', v_dia, 'texto', v_txt, 'ontem', v_ontem);
end;
$fn$;

revoke all on function public.mbway_falhas_por_dia(int) from public, anon, service_role;
revoke all on function public.mbway_alerta_falhas(date) from public, anon, service_role;
grant execute on function public.mbway_falhas_por_dia(int) to authenticated;
grant execute on function public.mbway_alerta_falhas(date) to authenticated;
