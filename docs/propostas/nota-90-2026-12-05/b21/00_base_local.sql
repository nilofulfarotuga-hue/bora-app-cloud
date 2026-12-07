-- B21 · base de brincar para a prova LOCAL (Postgres do contentor).
-- Copia só o que a PROPOSTA usa de produção, lido por SELECT a 06/12/2026
-- (information_schema.columns e pg_get_functiondef): colunas de restaurants,
-- platform_settings e partner_status_override; funções is_admin (sem a lista
-- de e-mails do dono), _parceiro_pode_loja, _parse_hhmm_to_minutes e
-- is_partner_open (cópia fiel, para provar que o 25/12 fica fechado no
-- servidor). NÃO é para aplicar em lado nenhum além da base descartável.

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;

create schema auth;
grant usage on schema public, auth to anon, authenticated;
create table auth.users (id uuid primary key, email text, raw_app_meta_data jsonb default '{}'::jsonb);
insert into auth.users values
  ('00000000-0000-0000-0000-00000000000a', 'admin@prova.local', '{"role":"admin"}'),
  ('00000000-0000-0000-0000-00000000000b', 'dono@prova.local', '{}'),
  ('00000000-0000-0000-0000-00000000000c', 'outro@prova.local', '{}');
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant execute on function auth.uid() to anon, authenticated;

create function public.is_admin() returns boolean
language plpgsql stable security definer set search_path to 'public' as $$
declare v_uid uuid := auth.uid();
begin
  if v_uid is null then return false; end if;
  return exists (select 1 from auth.users where id = v_uid
                  and coalesce(raw_app_meta_data->>'role','') = 'admin');
end $$;

create table public.platform_settings (
  key text primary key, value jsonb not null, description text, category text,
  updated_at timestamptz not null default now(), updated_by uuid,
  is_secret boolean not null default false);
alter table public.platform_settings enable row level security;

create table public.restaurants (
  id text primary key, name text, user_ uuid, user_id uuid,
  is_online boolean default true, business_hours jsonb, approval_status text);
alter table public.restaurants enable row level security;

create table public.partner_status_override (
  id uuid primary key default gen_random_uuid(), restaurant_id text, forced_state text,
  reason text, starts_at timestamptz, ends_at timestamptz, set_by_admin uuid,
  created_at timestamptz default now());

CREATE FUNCTION public._parceiro_pode_loja(p_restaurant_id text)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  SELECT auth.uid() IS NOT NULL AND (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.restaurants r
                WHERE r.id = p_restaurant_id
                  AND (r.user_id = auth.uid() OR r.user_ = auth.uid())));
$function$;

CREATE FUNCTION public._parse_hhmm_to_minutes(p_hhmm text)
 RETURNS integer LANGUAGE plpgsql IMMUTABLE SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_h INT; v_m INT; v_parts TEXT[];
BEGIN
  IF p_hhmm IS NULL OR p_hhmm = '' THEN RETURN NULL; END IF;
  v_parts := string_to_array(p_hhmm, ':');
  IF array_length(v_parts, 1) <> 2 THEN RETURN NULL; END IF;
  v_h := NULLIF(v_parts[1], '')::INT;
  v_m := NULLIF(v_parts[2], '')::INT;
  IF v_h IS NULL OR v_m IS NULL THEN RETURN NULL; END IF;
  IF v_h NOT BETWEEN 0 AND 23 OR v_m NOT BETWEEN 0 AND 59 THEN RETURN NULL; END IF;
  RETURN v_h * 60 + v_m;
EXCEPTION WHEN OTHERS THEN RETURN NULL;
END;
$function$;

-- Cópia fiel do is_partner_open de produção (06/12/2026).
CREATE FUNCTION public.is_partner_open(p_restaurant_id text, p_at timestamp with time zone DEFAULT now())
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_override RECORD; v_hours JSONB; v_special JSONB; v_day_key TEXT; v_day_hours JSONB;
  v_at_local TIMESTAMP; v_at_minutes INT; v_open_minutes INT; v_close_minutes INT;
  v_break_start INT; v_break_end INT; v_is_open BOOLEAN; v_closes_in INT;
  i INT; v_d DATE; v_dh JSONB; v_o INT; v_bs INT; v_be INT; v_next_min INT; v_next_day DATE;
  v_dias TEXT[] := ARRAY['domingo','segunda','terça','quarta','quinta','sexta','sábado'];
BEGIN
  SELECT forced_state, ends_at, reason INTO v_override FROM public.partner_status_override
   WHERE restaurant_id = p_restaurant_id AND starts_at <= p_at AND (ends_at IS NULL OR ends_at > p_at)
   ORDER BY starts_at DESC LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('is_open', v_override.forced_state = 'open', 'override_active', true,
      'override_reason', v_override.reason, 'override_ends_at', v_override.ends_at,
      'closes_in_minutes', NULL, 'opens_at', NULL);
  END IF;
  SELECT business_hours INTO v_hours FROM public.restaurants WHERE id = p_restaurant_id;
  IF v_hours IS NULL OR jsonb_typeof(v_hours) != 'object' THEN
    RETURN jsonb_build_object('is_open', true, 'override_active', false,
      'closes_in_minutes', NULL, 'opens_at', NULL, 'note', 'no_hours_configured');
  END IF;
  v_at_local   := (p_at AT TIME ZONE 'Europe/Lisbon')::TIMESTAMP;
  v_at_minutes := EXTRACT(HOUR FROM v_at_local)::INT * 60 + EXTRACT(MINUTE FROM v_at_local)::INT;
  IF v_hours ? 'special_dates' AND jsonb_typeof(v_hours->'special_dates') = 'array' THEN
    SELECT elem INTO v_special FROM jsonb_array_elements(v_hours->'special_dates') elem
     WHERE (elem->>'date')::DATE = v_at_local::DATE LIMIT 1;
    IF FOUND THEN v_day_hours := v_special; END IF;
  END IF;
  IF v_day_hours IS NULL THEN
    v_day_key := CASE EXTRACT(DOW FROM v_at_local)::INT
                   WHEN 0 THEN 'sun' WHEN 1 THEN 'mon' WHEN 2 THEN 'tue'
                   WHEN 3 THEN 'wed' WHEN 4 THEN 'thu' WHEN 5 THEN 'fri' WHEN 6 THEN 'sat' END;
    v_day_hours := v_hours->v_day_key;
  END IF;
  v_is_open := false;
  IF v_day_hours IS NOT NULL AND jsonb_typeof(v_day_hours) = 'object'
     AND (v_day_hours->>'closed')::BOOLEAN IS NOT TRUE THEN
    v_open_minutes  := public._parse_hhmm_to_minutes(v_day_hours->>'open');
    v_close_minutes := public._parse_hhmm_to_minutes(v_day_hours->>'close');
    IF v_open_minutes IS NULL OR v_close_minutes IS NULL THEN
      RETURN jsonb_build_object('is_open', true, 'override_active', false,
        'closes_in_minutes', NULL, 'opens_at', NULL, 'note', 'unparseable_hours');
    END IF;
    IF v_close_minutes <= v_open_minutes THEN
      v_is_open := v_at_minutes >= v_open_minutes OR v_at_minutes < v_close_minutes;
      IF v_is_open THEN
        v_closes_in := CASE WHEN v_at_minutes >= v_open_minutes THEN (1440 - v_at_minutes) + v_close_minutes
                            ELSE v_close_minutes - v_at_minutes END;
      END IF;
    ELSE
      v_is_open := v_at_minutes >= v_open_minutes AND v_at_minutes < v_close_minutes;
      IF v_is_open THEN v_closes_in := v_close_minutes - v_at_minutes; END IF;
    END IF;
    v_break_start := public._parse_hhmm_to_minutes(v_day_hours->>'break_start');
    v_break_end   := public._parse_hhmm_to_minutes(v_day_hours->>'break_end');
    IF v_is_open AND v_break_start IS NOT NULL AND v_break_end IS NOT NULL AND v_break_start < v_break_end THEN
      IF v_at_minutes >= v_break_start AND v_at_minutes < v_break_end THEN
        RETURN jsonb_build_object('is_open', false, 'override_active', false,
          'closes_in_minutes', NULL, 'opens_at', v_day_hours->>'break_end', 'opens_dia', 'hoje',
          'opens_at_ts', (v_at_local::DATE + make_interval(mins => v_break_end)) AT TIME ZONE 'Europe/Lisbon',
          'em_pausa', true);
      ELSIF v_at_minutes < v_break_start AND (v_closes_in IS NULL OR v_break_start - v_at_minutes < v_closes_in) THEN
        v_closes_in := v_break_start - v_at_minutes;
      END IF;
    END IF;
    IF v_is_open THEN
      RETURN jsonb_build_object('is_open', true, 'override_active', false,
        'closes_in_minutes', v_closes_in, 'opens_at', NULL);
    END IF;
  END IF;
  FOR i IN 0..7 LOOP
    v_d := v_at_local::DATE + i; v_dh := NULL;
    IF v_hours ? 'special_dates' AND jsonb_typeof(v_hours->'special_dates') = 'array' THEN
      SELECT elem INTO v_dh FROM jsonb_array_elements(v_hours->'special_dates') elem
       WHERE (elem->>'date')::DATE = v_d LIMIT 1;
    END IF;
    IF v_dh IS NULL THEN
      v_dh := v_hours->(CASE EXTRACT(DOW FROM v_d)::INT
                 WHEN 0 THEN 'sun' WHEN 1 THEN 'mon' WHEN 2 THEN 'tue'
                 WHEN 3 THEN 'wed' WHEN 4 THEN 'thu' WHEN 5 THEN 'fri' WHEN 6 THEN 'sat' END);
    END IF;
    CONTINUE WHEN v_dh IS NULL OR jsonb_typeof(v_dh) != 'object' OR (v_dh->>'closed')::BOOLEAN IS TRUE;
    v_o := public._parse_hhmm_to_minutes(v_dh->>'open');
    CONTINUE WHEN v_o IS NULL;
    IF i = 0 THEN
      IF v_at_minutes < v_o THEN v_next_min := v_o; v_next_day := v_d; EXIT; END IF;
      v_bs := public._parse_hhmm_to_minutes(v_dh->>'break_start');
      v_be := public._parse_hhmm_to_minutes(v_dh->>'break_end');
      IF v_bs IS NOT NULL AND v_be IS NOT NULL AND v_bs < v_be AND v_at_minutes >= v_bs AND v_at_minutes < v_be THEN
        v_next_min := v_be; v_next_day := v_d; EXIT;
      END IF;
    ELSE
      v_next_min := v_o; v_next_day := v_d; EXIT;
    END IF;
  END LOOP;
  RETURN jsonb_build_object('is_open', false, 'override_active', false, 'closes_in_minutes', NULL,
    'opens_at', CASE WHEN v_next_min IS NULL THEN NULL
                     ELSE lpad((v_next_min / 60)::TEXT, 2, '0') || ':' || lpad((v_next_min % 60)::TEXT, 2, '0') END,
    'opens_dia', CASE WHEN v_next_day IS NULL THEN NULL WHEN v_next_day = v_at_local::DATE THEN 'hoje'
                      WHEN v_next_day = v_at_local::DATE + 1 THEN 'amanhã'
                      ELSE v_dias[EXTRACT(DOW FROM v_next_day)::INT + 1] END,
    'opens_at_ts', CASE WHEN v_next_day IS NULL THEN NULL
                        ELSE (v_next_day + make_interval(mins => v_next_min)) AT TIME ZONE 'Europe/Lisbon' END);
END;
$function$;

-- Loja de teste: todos os dias 10:00–22:00.
insert into public.restaurants (id, name, user_id, business_hours) values
  ('loja-prova', 'Loja de Prova', '00000000-0000-0000-0000-00000000000b',
   '{"mon":{"open":"10:00","close":"22:00","closed":false},
     "tue":{"open":"10:00","close":"22:00","closed":false},
     "wed":{"open":"10:00","close":"22:00","closed":false},
     "thu":{"open":"10:00","close":"22:00","closed":false},
     "fri":{"open":"10:00","close":"22:00","closed":false},
     "sat":{"open":"10:00","close":"22:00","closed":false},
     "sun":{"open":"10:00","close":"22:00","closed":false},
     "special_dates":[{"date":"2026-12-08","closed":true}]}');
