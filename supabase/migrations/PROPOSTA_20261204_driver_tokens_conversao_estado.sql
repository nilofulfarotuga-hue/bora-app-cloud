-- Missão ganhos-simples-2026-12-04 — BLOCO T (converter tokens).
--
-- SÓ LEITURA. Diz ao ecrã quanto o estafeta ainda pode converter AGORA, com as
-- MESMAS regras e a MESMA semana de driver_convert_tokens (que não muda):
--   limite A: no máximo token_withdrawal_max_pct_weekly % do saldo atual, contando
--             o que já converteu esta semana;
--   limite B: no máximo token_withdrawal_max_eur_weekly € por semana.
-- A app deixa de calcular "50% do saldo" sozinha (dava um número errado depois
-- da 1.ª conversão e não sabia do teto em euros).

CREATE OR REPLACE FUNCTION public.driver_tokens_conversao_estado()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid       uuid := auth.uid();
  v_balance   integer;
  v_pct       numeric;
  v_max_eur   numeric;
  v_valor     numeric;
  v_ini       timestamptz;
  v_ja_eur    numeric;
  v_ja_tk     integer;
  v_cap_pct   integer;
  v_cap_eur   integer;
  v_pode      integer;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'auth_required');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM drivers WHERE id = v_uid) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'not_a_driver');
  END IF;

  SELECT (value::text)::numeric INTO v_pct FROM platform_settings WHERE key = 'token_withdrawal_max_pct_weekly';
  v_pct := COALESCE(v_pct, 50);
  SELECT (value::text)::numeric INTO v_max_eur FROM platform_settings WHERE key = 'token_withdrawal_max_eur_weekly';
  v_max_eur := COALESCE(v_max_eur, 10);
  SELECT (value::text)::numeric INTO v_valor FROM platform_settings WHERE key = 'token_value_cents_x100';
  v_valor := COALESCE(v_valor, 50) / 10000.0;

  v_balance := COALESCE(get_user_tokens(v_uid), 0);
  v_ini := date_trunc('week', now());   -- a mesma semana de driver_convert_tokens

  SELECT COALESCE(sum(amount), 0) INTO v_ja_eur
    FROM driver_transactions
   WHERE driver_id = v_uid AND type = 'token_conversion' AND status = 'completed'
     AND created_at >= v_ini;
  v_ja_tk := ROUND(v_ja_eur / v_valor)::integer;

  v_cap_pct := FLOOR(v_balance * v_pct / 100.0)::integer - v_ja_tk;
  v_cap_eur := FLOOR(GREATEST(v_max_eur - v_ja_eur, 0) / v_valor)::integer;
  v_pode := GREATEST(LEAST(v_cap_pct, v_cap_eur, v_balance), 0);

  RETURN jsonb_build_object(
    'ok', true,
    'saldo_tokens', v_balance,
    'saldo_cents', ROUND(v_balance * v_valor * 100)::integer,
    'convertidos_semana_tokens', v_ja_tk,
    'convertidos_semana_cents', ROUND(v_ja_eur * 100)::integer,
    'pode_converter_tokens', v_pode,
    'pode_converter_cents', ROUND(v_pode * v_valor * 100)::integer,
    'max_pct', v_pct,
    'max_eur_semana', v_max_eur,
    'valor_token_eur', v_valor
  );
END
$function$;

REVOKE ALL ON FUNCTION public.driver_tokens_conversao_estado() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.driver_tokens_conversao_estado() TO authenticated;

COMMENT ON FUNCTION public.driver_tokens_conversao_estado() IS
  'Só leitura. Quanto o estafeta ainda pode converter agora (mesmas regras de driver_convert_tokens). Missão ganhos-simples-2026-12-04.';
