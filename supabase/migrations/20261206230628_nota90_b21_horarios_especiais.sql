-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b21_horarios_especiais.sql (texto igual ao de produção).
-- PROPOSTA (NÃO APLICADA) · nota-90 B21 · 06/12/2026
-- Horários especiais e feriados: o parceiro marca um dia FECHADO ou com
-- HORÁRIO DIFERENTE (Natal, passagem de ano, 27/11 Dia da Cidade da Guarda…),
-- com um nome opcional ("Natal"). Fica em restaurants.business_hours ->
-- special_dates, o mesmo sítio que o is_partner_open, a janela do agendamento
-- (_sched_windows_core) e a app já leem: nada muda nos outros dias.
--
-- O que traz:
--   1. interruptor platform_settings.feature_horarios_especiais (nasce DESLIGADO);
--   2. partner_dia_especial(...) — o parceiro (ou o admin) grava/apaga UM dia;
--   3. admin_dias_especiais_lojas(p_dias) — o painel lista os dias especiais
--      de todas as lojas dos próximos N dias (ver/exportar).
-- Não toca em dinheiro, pedidos, RLS de orders/wallets/ledger nem no despacho.
-- Idempotente: pode correr duas vezes.

insert into public.platform_settings (key, value, description, category)
values ('feature_horarios_especiais', 'false'::jsonb,
        'nota-90 B21: o parceiro marca dias fechados ou com horário diferente (Natal, passagem de ano, feriado da Guarda) e o cliente vê o aviso na loja e no agendamento.',
        'parceiro')
on conflict (key) do nothing;

create or replace function public.partner_dia_especial(
  p_restaurant_id text,
  p_data date,
  p_fechado boolean default true,
  p_abre text default null,
  p_fecha text default null,
  p_nome text default null,
  p_apagar boolean default false
) returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
  v_ligado boolean;
  v_hours jsonb;
  v_outros jsonb;
  v_nome text;
  v_entrada jsonb;
  v_futuros int;
  v_hhmm constant text := '^([01][0-9]|2[0-3]):[0-5][0-9]$';
begin
  if not public._parceiro_pode_loja(p_restaurant_id) then
    return jsonb_build_object('ok', false, 'error', 'forbidden');
  end if;
  select coalesce((select value #>> '{}' from public.platform_settings
                    where key = 'feature_horarios_especiais'), 'false') = 'true'
    into v_ligado;
  if not v_ligado and not public.is_admin() then
    return jsonb_build_object('ok', false, 'error', 'desligado');
  end if;
  if p_data is null or p_data < v_hoje or p_data > v_hoje + 400 then
    return jsonb_build_object('ok', false, 'error', 'data_invalida');
  end if;

  -- for update: duas gravações ao mesmo tempo (parceiro e admin, ou dois
  -- aparelhos) esperam uma pela outra em vez de uma apagar a outra.
  select coalesce(business_hours, '{}'::jsonb) into v_hours
    from public.restaurants where id = p_restaurant_id
    for update;
  if not found then
    return jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  end if;
  if jsonb_typeof(v_hours) <> 'object' then v_hours := '{}'::jsonb; end if;

  select coalesce(jsonb_agg(e), '[]'::jsonb) into v_outros
    from jsonb_array_elements(case when jsonb_typeof(v_hours->'special_dates') = 'array'
                                   then v_hours->'special_dates' else '[]'::jsonb end) e
   where (e->>'date') is distinct from p_data::text;

  if p_apagar then
    v_hours := v_hours || jsonb_build_object('special_dates', v_outros);
    update public.restaurants set business_hours = v_hours where id = p_restaurant_id;
    return jsonb_build_object('ok', true, 'apagado', p_data::text);
  end if;

  v_nome := nullif(left(btrim(coalesce(p_nome, '')), 40), '');
  if coalesce(p_fechado, true) then
    v_entrada := jsonb_strip_nulls(jsonb_build_object(
      'date', p_data::text, 'closed', true, 'nome', v_nome));
  else
    if p_abre is null or p_fecha is null or p_abre !~ v_hhmm or p_fecha !~ v_hhmm
       or p_abre = p_fecha then
      return jsonb_build_object('ok', false, 'error', 'horario_invalido');
    end if;
    -- break_start/break_end a null de propósito: o dia especial não herda a
    -- pausa do dia da semana (o is_partner_open lê este objeto inteiro).
    v_entrada := jsonb_build_object('date', p_data::text, 'closed', false,
      'open', p_abre, 'close', p_fecha, 'break_start', null, 'break_end', null)
      || case when v_nome is null then '{}'::jsonb else jsonb_build_object('nome', v_nome) end;
  end if;

  select count(*) into v_futuros from jsonb_array_elements(v_outros) e
   where (e->>'date') ~ '^\d{4}-\d{2}-\d{2}$' and (e->>'date')::date >= v_hoje;
  if v_futuros >= 60 then
    return jsonb_build_object('ok', false, 'error', 'demasiadas_datas');
  end if;

  v_hours := v_hours || jsonb_build_object('special_dates', v_outros || jsonb_build_array(v_entrada));
  update public.restaurants set business_hours = v_hours where id = p_restaurant_id;
  return jsonb_build_object('ok', true, 'dia', v_entrada);
end;
$function$;

revoke all on function public.partner_dia_especial(text, date, boolean, text, text, text, boolean) from public, anon;
grant execute on function public.partner_dia_especial(text, date, boolean, text, text, text, boolean) to authenticated;

create or replace function public.admin_dias_especiais_lojas(p_dias int default 60)
returns table (restaurant_id text, loja text, data date, fechado boolean,
               abre text, fecha text, nome text)
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_hoje date := (now() at time zone 'Europe/Lisbon')::date;
begin
  if not public.is_admin() then
    raise exception 'admin_required' using errcode = '42501';
  end if;
  return query
  select r.id, r.name, (e->>'date')::date,
         coalesce((e->>'closed')::boolean, false),
         e->>'open', e->>'close', e->>'nome'
    from public.restaurants r,
         jsonb_array_elements(case when jsonb_typeof(r.business_hours->'special_dates') = 'array'
                                   then r.business_hours->'special_dates' else '[]'::jsonb end) e
   where (e->>'date') ~ '^\d{4}-\d{2}-\d{2}$'
     and (e->>'date')::date between v_hoje and v_hoje + greatest(1, least(coalesce(p_dias, 60), 400))
   order by 3, 2;
end;
$function$;

revoke all on function public.admin_dias_especiais_lojas(int) from public, anon;
grant execute on function public.admin_dias_especiais_lojas(int) to authenticated;
