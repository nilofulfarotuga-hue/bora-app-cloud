-- Missão robos-sabem-tudo-2026-12-08. Conserto da voz_lojas_abertas (migração 20261208160715):
-- uma loja em pausa até depois da hora de fecho de hoje (ex.: farmácia que avisou "hoje estamos fechados" e ficou
-- em pausa até às 23:59) aparecia em "abre hoje às 23:59". Agora só entra em "abre hoje mais tarde" se a pausa
-- acabar antes do fecho; senão fica em "fechadas hoje".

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
           case when x.pausa_ate > now() and coalesce((x.e ->> 'is_open')::boolean, true)
                     and (x.e ->> 'closes_in_minutes') is not null
                     and x.pausa_ate < now() + make_interval(mins => (x.e ->> 'closes_in_minutes')::int)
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
