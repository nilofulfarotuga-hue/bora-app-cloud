-- Missão esconder-parte-bora-limpeza-2026-12-15
-- Ordem do Danilo (15/12/2026 16:13, "avança sim, tira"): a parte da Bora não aparece a clientes
-- nem a visitantes. Os valores NÃO mudam, só deixam de ser mostrados.
--
-- O que faz:
--  1) Copia as contas atuais de cleaning_quote / cleaning_quote_at / cleaning_quote_team para três
--     funções internas (_cleaning_quote_calc, _cleaning_quote_at_calc, _cleaning_quote_team_calc).
--     A cópia é feita a partir da definição que está no servidor (pg_get_functiondef), trocando só
--     o nome; por isso a conta é exatamente a mesma, letra a letra. As internas ficam fechadas a
--     anon e authenticated (só o dono e o service_role as correm).
--  2) As 3 funções de reserva (create_cleaning_booking, create_cleaning_booking_antes_equipa_20261119
--     e generate_recurring_bookings) passam a chamar as internas: continuam a receber
--     bora_fee_cents e cleaner_earnings_cents como antes.
--  3) As 3 públicas devolvem o mesmo que a interna, sem bora_fee_cents nem cleaner_earnings_cents
--     (no topo e dentro de cada elemento de shares). Mesma assinatura, mesmos valores por defeito,
--     mesmas permissões (cleaning_quote e _at: anon + authenticated; _team: só authenticated).
--
-- Cada troca de nome confere quantas vezes o texto aparece; se não for o esperado, a migração pára
-- e nada muda.


-- 1) Internas: cópia exata das contas atuais --------------------------------------------------

CREATE OR REPLACE FUNCTION pg_temp._trocar(p_src text, p_de text, p_para text, p_esperado int, p_onde text)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_n int := (length(p_src) - length(replace(p_src, p_de, ''))) / length(p_de);
BEGIN
  IF v_n <> p_esperado THEN
    RAISE EXCEPTION 'esconder_parte_bora: em % esperava % vez(es) "%", encontrei %', p_onde, p_esperado, p_de, v_n;
  END IF;
  RETURN replace(p_src, p_de, p_para);
END $f$;

DO $m$
DECLARE
  v_def text;
BEGIN
  -- cleaning_quote -> _cleaning_quote_calc (a conta base)
  v_def := pg_get_functiondef('public.cleaning_quote(text,text,text,integer,text,text)'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'FUNCTION public.cleaning_quote(', 'FUNCTION public._cleaning_quote_calc(', 1, 'cleaning_quote');
  EXECUTE v_def;

  -- cleaning_quote_at -> _cleaning_quote_at_calc (chama a base interna)
  v_def := pg_get_functiondef('public.cleaning_quote_at(text,text,text,integer,text,text,double precision,double precision)'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'FUNCTION public.cleaning_quote_at(', 'FUNCTION public._cleaning_quote_at_calc(', 1, 'cleaning_quote_at');
  v_def := pg_temp._trocar(v_def, 'public.cleaning_quote(', 'public._cleaning_quote_calc(', 1, 'cleaning_quote_at');
  EXECUTE v_def;

  -- cleaning_quote_team -> _cleaning_quote_team_calc (chama a _at interna)
  v_def := pg_get_functiondef('public.cleaning_quote_team(text,text,text,integer,text,text,double precision,double precision,integer)'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'FUNCTION public.cleaning_quote_team(', 'FUNCTION public._cleaning_quote_team_calc(', 1, 'cleaning_quote_team');
  v_def := pg_temp._trocar(v_def, 'public.cleaning_quote_at(', 'public._cleaning_quote_at_calc(', 1, 'cleaning_quote_team');
  EXECUTE v_def;
END $m$;

REVOKE ALL ON FUNCTION public._cleaning_quote_calc(text,text,text,integer,text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._cleaning_quote_at_calc(text,text,text,integer,text,text,double precision,double precision) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._cleaning_quote_team_calc(text,text,text,integer,text,text,double precision,double precision,integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._cleaning_quote_calc(text,text,text,integer,text,text) TO service_role;
GRANT EXECUTE ON FUNCTION public._cleaning_quote_at_calc(text,text,text,integer,text,text,double precision,double precision) TO service_role;
GRANT EXECUTE ON FUNCTION public._cleaning_quote_team_calc(text,text,text,integer,text,text,double precision,double precision,integer) TO service_role;

COMMENT ON FUNCTION public._cleaning_quote_calc(text,text,text,integer,text,text) IS
  'Conta interna da limpeza (com a parte da Bora). Só para funções do servidor. A app usa cleaning_quote, que não mostra a parte da Bora. 15/12/2026.';
COMMENT ON FUNCTION public._cleaning_quote_at_calc(text,text,text,integer,text,text,double precision,double precision) IS
  'Conta interna da limpeza com deslocação (com a parte da Bora). Só para funções do servidor. 15/12/2026.';
COMMENT ON FUNCTION public._cleaning_quote_team_calc(text,text,text,integer,text,text,double precision,double precision,integer) IS
  'Conta interna da limpeza em equipa (com a parte da Bora). Usada por create_cleaning_booking e generate_recurring_bookings. 15/12/2026.';

-- 2) Reservas passam a usar as internas -------------------------------------------------------

DO $m$
DECLARE
  v_def text;
BEGIN
  v_def := pg_get_functiondef('public.create_cleaning_booking(text,text,text,integer,timestamp with time zone,text,text,text,text,text,text,double precision,double precision,text,uuid,text,integer,uuid)'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'public.cleaning_quote_team(', 'public._cleaning_quote_team_calc(', 1, 'create_cleaning_booking');
  EXECUTE v_def;

  v_def := pg_get_functiondef('public.create_cleaning_booking_antes_equipa_20261119(text,text,text,integer,timestamp with time zone,text,text,text,text,text,text,double precision,double precision,text,uuid,text)'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'public.cleaning_quote_at(', 'public._cleaning_quote_at_calc(', 1, 'create_cleaning_booking_antes_equipa_20261119');
  EXECUTE v_def;

  v_def := pg_get_functiondef('public.generate_recurring_bookings()'::regprocedure);
  v_def := pg_temp._trocar(v_def, 'public.cleaning_quote_team(', 'public._cleaning_quote_team_calc(', 1, 'generate_recurring_bookings');
  EXECUTE v_def;
END $m$;

-- 3) Públicas: o mesmo resultado sem a parte da Bora -------------------------------------------

CREATE OR REPLACE FUNCTION public._cleaning_quote_sem_parte_bora(p_q jsonb)
RETURNS jsonb LANGUAGE sql IMMUTABLE SET search_path = public AS $$
  SELECT CASE
    WHEN p_q IS NULL THEN NULL
    WHEN jsonb_typeof(p_q -> 'shares') = 'array' THEN
      (p_q - 'bora_fee_cents' - 'cleaner_earnings_cents')
      || jsonb_build_object('shares', COALESCE(
           (SELECT jsonb_agg(e.s - 'bora_fee_cents' - 'cleaner_earnings_cents' ORDER BY e.o)
              FROM jsonb_array_elements(p_q -> 'shares') WITH ORDINALITY AS e(s, o)),
           '[]'::jsonb))
    ELSE p_q - 'bora_fee_cents' - 'cleaner_earnings_cents'
  END
$$;
REVOKE ALL ON FUNCTION public._cleaning_quote_sem_parte_bora(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._cleaning_quote_sem_parte_bora(jsonb) TO service_role;

CREATE OR REPLACE FUNCTION public.cleaning_quote(
  p_cleaning_type text, p_pricing_mode text, p_home_size text DEFAULT NULL::text,
  p_hours integer DEFAULT NULL::integer, p_recurrence text DEFAULT 'single'::text,
  p_products_by text DEFAULT 'client'::text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  -- 15/12/2026: sem a parte da Bora (ordem do Danilo). A conta está em _cleaning_quote_calc.
  SELECT public._cleaning_quote_sem_parte_bora(
    public._cleaning_quote_calc(p_cleaning_type, p_pricing_mode, p_home_size, p_hours, p_recurrence, p_products_by));
$$;

CREATE OR REPLACE FUNCTION public.cleaning_quote_at(
  p_cleaning_type text, p_pricing_mode text, p_home_size text, p_hours integer,
  p_recurrence text, p_products_by text, p_lat double precision, p_lng double precision)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  -- 15/12/2026: sem a parte da Bora (ordem do Danilo). A conta está em _cleaning_quote_at_calc.
  SELECT public._cleaning_quote_sem_parte_bora(
    public._cleaning_quote_at_calc(p_cleaning_type, p_pricing_mode, p_home_size, p_hours,
                                   p_recurrence, p_products_by, p_lat, p_lng));
$$;

CREATE OR REPLACE FUNCTION public.cleaning_quote_team(
  p_cleaning_type text, p_pricing_mode text, p_home_size text, p_hours integer,
  p_recurrence text, p_products_by text, p_lat double precision, p_lng double precision,
  p_team_size integer DEFAULT 1)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  -- 15/12/2026: sem a parte da Bora (ordem do Danilo). A conta está em _cleaning_quote_team_calc.
  SELECT public._cleaning_quote_sem_parte_bora(
    public._cleaning_quote_team_calc(p_cleaning_type, p_pricing_mode, p_home_size, p_hours,
                                     p_recurrence, p_products_by, p_lat, p_lng, p_team_size));
$$;

-- Permissões das públicas ficam como estavam (CREATE OR REPLACE mantém-nas); repete-se para ficar escrito.
GRANT EXECUTE ON FUNCTION public.cleaning_quote(text,text,text,integer,text,text) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cleaning_quote_at(text,text,text,integer,text,text,double precision,double precision) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.cleaning_quote_team(text,text,text,integer,text,text,double precision,double precision,integer) TO authenticated, service_role;

