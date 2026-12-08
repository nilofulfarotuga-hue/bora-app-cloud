-- Missão robos-sabem-tudo-2026-12-08 (pedido do Danilo 08/12 14:21: "quais os restaurantes que estão abertos hoje?"
-- tem de dar a lista certa; o robô tem de ter acesso a tudo, mas só ao que a app mostra).
--
-- 1) voz_lojas_abertas(p_tipo): lojas que a app mostra, de um tipo, com quem está aberto AGORA (e até que horas), quem
--    ainda abre HOJE mais tarde (e a que horas) e quem está fechado o dia todo. Só leitura, sem dados privados das lojas.
--    Para o voz-cerebro (WhatsApp e telefone): só service_role.
-- 2) "Lojas que a app mostra" = approved + is_active_admin + não "em breve" + não só-lista-de-permissão + não demo
--    (a mesma regra que a voz_procurar_loja ganhou às 15:06 na migração voz_procurar_loja_regra_da_app_2026_12_08,
--    aplicada por outra sessão e guardada no repo em 20261208150616_*). A wa_estado_lojas ainda não a tinha: o robô
--    dava o Lidl e a Pizza Hut (desligados pela equipa) como "disponíveis na app".
-- 3) voz_info_entrega(): tempo de entrega real (mediana dos últimos 30 dias, por tipo) e o pedido mínimo / taxa de
--    pedido pequeno (as mesmas chaves que o carrinho da app lê). A assistente dizia "não tenho" às duas perguntas.
-- Sem REVOKE (regra da missão): as funções novas recusam quem não é o servidor (service_role) ou o dono da base.

create or replace function public.voz_lojas_abertas(p_tipo text default 'todas')
returns jsonb
language plpgsql
stable security definer
set search_path to 'public', 'extensions'
as $function$
declare
  t text := lower(extensions.unaccent(trim(coalesce(p_tipo, ''))));
  v_tipo text;
  v_agora timestamp := (now() at time zone 'Europe/Lisbon');
  v jsonb;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'voz_lojas_abertas: só para o servidor';
  end if;
  v_tipo := case
    when t ~ '(restaura|comida|comer|refei|takeaway|almo|jantar)' then 'restaurantes'
    when t ~ 'farmac' then 'farmacias'
    when t ~ '(mercado|supermerc)' then 'mercados'
    when t ~ '(festa|bolo|salgad|doce|sobremes|pastel)' then 'festas'
    when t ~ '^lojas?$' or t ~ '(retalho|eletro|roupa)' then 'lojas'
    else 'todas' end;

  with visiveis as (
    select r.id, r.name, r.category, coalesce(r.is_partner, false) as parceira, r.pausa_ate,
           public.is_partner_open(r.id, now()) as e
      from public.restaurants r
     where r.approval_status = 'approved'
       and coalesce(r.is_active_admin, true)
       and not coalesce(r.coming_soon, false)
       and not coalesce(r.so_lista_permissao, false)
       and not public.is_demo_restaurant(r.id)
       and r.name !~* '(demo|teste)'
       and (v_tipo = 'todas'
            or (v_tipo = 'restaurantes' and r.category = 'restaurant')
            or (v_tipo = 'farmacias' and r.category = 'pharmacy')
            or (v_tipo = 'mercados' and r.category = 'supermarket')
            or (v_tipo = 'festas' and r.category = 'festas')
            or (v_tipo = 'lojas' and r.category = 'store'))
  ),
  estado as (
    select x.*,
           coalesce((x.e ->> 'is_open')::boolean, true) and not coalesce(x.pausa_ate > now(), false) as aberta,
           case when x.pausa_ate > now() and (x.pausa_ate at time zone 'Europe/Lisbon')::date = v_agora::date
                     and coalesce((x.e ->> 'is_open')::boolean, true)
                  then to_char(x.pausa_ate at time zone 'Europe/Lisbon', 'HH24:MI')
                when not coalesce((x.e ->> 'is_open')::boolean, true) and x.e ->> 'opens_dia' = 'hoje'
                  then x.e ->> 'opens_at' end as abre_hoje_as,
           case when (x.e ->> 'closes_in_minutes') is not null
                  then to_char(v_agora + make_interval(mins => (x.e ->> 'closes_in_minutes')::int), 'HH24:MI') end as fecha_as,
           case when not coalesce((x.e ->> 'is_open')::boolean, true) and x.e ->> 'opens_dia' is distinct from 'hoje'
                  then trim(coalesce(x.e ->> 'opens_dia', '') || ' ' || coalesce(x.e ->> 'opens_at', '')) end as proxima_abertura
      from visiveis x
  )
  select jsonb_build_object(
    'agora', to_char(v_agora, 'HH24:MI'),
    'tipo', v_tipo,
    'abertas_agora', coalesce((select jsonb_agg(jsonb_build_object('nome', name, 'tipo', category, 'parceira', parceira,
                                 'fecha_as', fecha_as) order by parceira desc, name) from estado where aberta), '[]'::jsonb),
    'abrem_hoje_mais_tarde', coalesce((select jsonb_agg(jsonb_build_object('nome', name, 'tipo', category, 'parceira', parceira,
                                 'abre_as', abre_hoje_as) order by abre_hoje_as, name) from estado where not aberta and abre_hoje_as is not null), '[]'::jsonb),
    'fechadas_hoje', coalesce((select jsonb_agg(jsonb_build_object('nome', name, 'proxima_abertura', nullif(proxima_abertura, ''))
                                 order by name) from estado where not aberta and abre_hoje_as is null), '[]'::jsonb),
    'nota', 'Só as lojas que a app mostra, pelo horário de cada loja e as pausas (hora de Lisboa). Lojas que não estão aqui não estão na app.'
  ) into v;
  return v;
end $function$;

grant execute on function public.voz_lojas_abertas(text) to service_role;

-- 2) wa_estado_lojas: disponível/aberta só se a app a mostra (mesma regra da voz_procurar_loja).
create or replace function public.wa_estado_lojas(p_ids text[])
 returns jsonb
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'loja_id', r.id, 'loja', r.name,
    'disponivel_na_app', v.na_app,
    'em_pausa_ate', case when r.pausa_ate > now() then to_char(r.pausa_ate at time zone 'Europe/Lisbon', 'DD/MM HH24:MI') end,
    'aberta_agora', coalesce((o.e->>'is_open')::boolean, true) and not coalesce(r.pausa_ate > now(), false)
                    and v.na_app,
    'fecha_daqui_a_min', o.e->'closes_in_minutes',
    'abre_as', o.e->'opens_at',
    'abre_dia', o.e->'opens_dia',
    'horario', r.business_hours) order by r.name), '[]'::jsonb)
  from public.restaurants r
  cross join lateral (select public.is_partner_open(r.id, now()) as e) o
  cross join lateral (select r.approval_status = 'approved' and coalesce(r.is_active_admin, true)
                             and not coalesce(r.coming_soon, false) and not coalesce(r.so_lista_permissao, false)
                             and not public.is_demo_restaurant(r.id) as na_app) v
  where r.id = any(p_ids)
$function$;

-- 3) voz_info_entrega
create or replace function public.voz_info_entrega()
returns jsonb
language plpgsql
stable security definer
set search_path to 'public'
as $function$
declare
  v_tempos jsonb;
  v_min int;
  v_taxa int;
  v_ligada boolean;
begin
  if coalesce(auth.role(), '') <> 'service_role' and session_user not in ('postgres', 'supabase_admin') then
    raise exception 'voz_info_entrega: só para o servidor';
  end if;

  select coalesce(jsonb_object_agg(tipo, jsonb_build_object('mediana_min', med, 'quase_todos_ate_min', p80, 'pedidos', n)), '{}'::jsonb)
    into v_tempos
    from (
      select case o.service_type when 'restaurant' then 'restaurantes' when 'storeShopping' then 'mercados_farmacia_lojas'
                                 when 'errand' then 'favores' end as tipo,
             count(*) as n,
             (round(percentile_cont(0.5) within group (order by extract(epoch from (o.delivered_at - o.created_at)) / 60) / 5) * 5)::int as med,
             (round(percentile_cont(0.8) within group (order by extract(epoch from (o.delivered_at - o.created_at)) / 60) / 5) * 5)::int as p80
        from public.orders o
       where o.status = 'delivered'
         and o.created_at > now() - interval '30 days'
         and o.delivered_at > o.created_at
         and o.delivered_at < o.created_at + interval '3 hours'
         and o.scheduled_for is null
         and not coalesce(o.is_test_order, false)
         and o.service_type in ('restaurant', 'storeShopping', 'errand')
       group by 1
      having count(*) >= 5
    ) t;

  select (select (value #>> '{}')::int from public.platform_settings where key = 'min_order_cents'),
         (select (value #>> '{}')::int from public.platform_settings where key = 'small_order_fee_cents'),
         (select (value #>> '{}')::boolean from public.platform_settings where key = 'small_order_fee_enabled')
    into v_min, v_taxa, v_ligada;

  return jsonb_build_object(
    'tempo_entrega_ultimos_30_dias', v_tempos,
    'nota_tempo', 'Tempo desde o pedido até à entrega, pedidos para já (não agendados). Depende da loja, da hora e da distância; a app mostra a estimativa de cada pedido.',
    'pedido_minimo', case when coalesce(v_ligada, false) and coalesce(v_min, 0) > 0 and coalesce(v_taxa, 0) > 0 then
        jsonb_build_object('ha_valor_minimo_obrigatorio', false,
                           'abaixo_de_eur', round(v_min / 100.0, 2), 'taxa_pedido_pequeno_eur', round(v_taxa / 100.0, 2),
                           'regra', 'Não há mínimo obrigatório. Em restaurantes, mercados e lojas, se os produtos somarem menos do que abaixo_de_eur, há uma taxa de pedido pequeno, numa linha à parte no carrinho; algumas lojas têm valor próprio, e o carrinho mostra sempre quanto falta.')
      else jsonb_build_object('ha_valor_minimo_obrigatorio', false, 'regra', 'Não há valor mínimo nem taxa de pedido pequeno neste momento.') end
  );
end $function$;

grant execute on function public.voz_info_entrega() to service_role;
