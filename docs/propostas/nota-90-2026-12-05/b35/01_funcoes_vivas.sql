-- B35 · cópias VERBATIM das funções vivas da produção (lidas por SELECT pg_get_functiondef
-- a 06/12/2026). O correr_prova.sh confere o md5(prosrc) de cada uma com o da produção.
-- Mais os gatilhos de wallet_transactions, o trg_set_dispatch_calling_since e o
-- trg_zy_preassign_to_offer, com a mesma definição que têm na produção.

CREATE OR REPLACE FUNCTION public._haversine_km(lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision)
 RETURNS double precision
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  select case
    when lat1 is null or lng1 is null or lat2 is null or lng2 is null then null
    else 6371.0 * 2 * asin(sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2)
      + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)))
  end;
$function$;

CREATE OR REPLACE FUNCTION public._haversine_km(lat1 numeric, lng1 numeric, lat2 numeric, lng2 numeric)
 RETURNS numeric
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT 6371.0 * 2 * asin(sqrt(
      power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
  ));
$function$;

CREATE OR REPLACE FUNCTION public.wallet_kinds_fora_do_saldo()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE PARALLEL SAFE
 SET search_path TO 'public', 'pg_temp'
AS $function$ SELECT ARRAY['refund_credit_tokens']::text[] $function$;

CREATE OR REPLACE FUNCTION public.wallet_recompute_balance(p_user_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_sum integer;
BEGIN
  IF p_user_id IS NULL THEN RETURN NULL; END IF;
  SELECT COALESCE(SUM(amount_cents), 0)::int INTO v_sum
    FROM public.wallet_transactions
   WHERE user_id = p_user_id
     AND kind <> ALL (public.wallet_kinds_fora_do_saldo());
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (p_user_id, v_sum, now())
  ON CONFLICT (user_id) DO UPDATE
    SET free_balance_cents = EXCLUDED.free_balance_cents,
        updated_at         = now()
    WHERE public.client_wallets.free_balance_cents IS DISTINCT FROM EXCLUDED.free_balance_cents;
  RETURN v_sum;
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_prev integer;
BEGIN
  INSERT INTO public.client_wallets (user_id, free_balance_cents, updated_at)
  VALUES (NEW.user_id, 0, now())
  ON CONFLICT (user_id) DO NOTHING;
  PERFORM 1 FROM public.client_wallets WHERE user_id = NEW.user_id FOR UPDATE;

  SELECT COALESCE(SUM(amount_cents), 0)::int INTO v_prev
    FROM public.wallet_transactions
   WHERE user_id = NEW.user_id
     AND kind <> ALL (public.wallet_kinds_fora_do_saldo());

  NEW.balance_after_cents := v_prev
    + CASE WHEN NEW.kind = ANY (public.wallet_kinds_fora_do_saldo()) THEN 0 ELSE NEW.amount_cents END;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF COALESCE(current_setting('bora.wallet_tx_manutencao', true), '') = 'on' THEN
    RETURN COALESCE(NEW, OLD);
  END IF;
  RAISE EXCEPTION 'wallet_transactions é só de acrescentar: corrige-se com uma linha nova de estorno, com o motivo escrito'
    USING ERRCODE = '55000';
END;
$function$;

CREATE OR REPLACE FUNCTION public._wallet_tx_sync_balance()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  PERFORM public.wallet_recompute_balance(NEW.user_id);
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public._set_dispatch_calling_since()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
BEGIN
  IF (TG_OP = 'INSERT' AND NEW.status = 'callingDriver')
     OR (TG_OP = 'UPDATE' AND NEW.status = 'callingDriver'
         AND OLD.status IS DISTINCT FROM 'callingDriver') THEN
    NEW.dispatch_calling_since          := now();
    NEW.dispatch_online_attempt_seconds := 0;
    NEW.dispatch_next_retry_at          := NULL;
    NEW.dispatch_last_tick_at           := NULL;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER trg_wallet_tx_aa_before_insert BEFORE INSERT ON public.wallet_transactions FOR EACH ROW EXECUTE FUNCTION _wallet_tx_before_insert();
CREATE TRIGGER trg_wallet_tx_append_only BEFORE DELETE OR UPDATE ON public.wallet_transactions FOR EACH ROW EXECUTE FUNCTION _wallet_tx_append_only();
CREATE CONSTRAINT TRIGGER trg_wallet_tx_zz_sync_balance AFTER INSERT ON public.wallet_transactions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION _wallet_tx_sync_balance();
CREATE TRIGGER trg_set_dispatch_calling_since BEFORE INSERT OR UPDATE OF status ON public.orders FOR EACH ROW EXECUTE FUNCTION _set_dispatch_calling_since();
CREATE TRIGGER trg_zy_preassign_to_offer BEFORE UPDATE OF status ON public.orders FOR EACH ROW WHEN (((new.status = 'callingDriver'::text) AND (old.status IS DISTINCT FROM 'callingDriver'::text))) EXECUTE FUNCTION _preassign_to_offer();
