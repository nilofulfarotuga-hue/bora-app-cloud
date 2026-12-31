-- 31/12/2026 · Favor com compra: o cliente paga o talão com cartão, MB Way ou dinheiro.
-- Ordem do Danilo 31/12 15:30-15:40 ("tem que ter as 3 opções: cartão, MB Way e dinheiro") e taxa de
-- compra 3 %, mínimo 1 €, IGUAL nos três meios (o DL 3/2010 não deixa cobrar mais por se usar cartão).
-- Interruptor: platform_settings.favor_compra_v2 (nasce DESLIGADO). Desligado = tudo como antes.
-- A taxa só conta em Favores em que o cliente a viu e aceitou ANTES de pedir (app nova).

-- ── cópias de segurança ────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.bkp_fn_favor_compra_20261231 (nome text PRIMARY KEY, definicao text NOT NULL, em timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.bkp_fn_favor_compra_20261231 ENABLE ROW LEVEL SECURITY;
INSERT INTO public.bkp_fn_favor_compra_20261231 (nome, definicao)
SELECT p.proname, pg_get_functiondef(p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
 WHERE n.nspname = 'public' AND p.proname IN ('finalize_errand_purchase','favor_diferenca_resultado','_create_order_core','_recibo_pedido')
ON CONFLICT (nome) DO NOTHING;

-- ── definições ─────────────────────────────────────────────────────────────────────────────────
INSERT INTO public.platform_settings (key, value, category, description) VALUES
 ('favor_compra_v2', 'false'::jsonb, 'favores', 'Favor com compra: o cliente paga o talão na app (cartão, MB Way ou dinheiro). Desligado = como antes de 31/12/2026.'),
 ('errand_purchase_fee_pct', '0.03'::jsonb, 'favores', 'Taxa de compra do Favor (0.03 = 3 %). Igual em cartão, MB Way e dinheiro. Só em pedidos em que o cliente a aceitou.'),
 ('errand_purchase_fee_min_cents', '100'::jsonb, 'favores', 'Taxa de compra do Favor: mínimo em cêntimos.'),
 ('errand_max_advance_online_cents', '10000'::jsonb, 'favores', 'Compra máxima de um Favor pago com cartão ou MB Way, em cêntimos (em dinheiro continua errand_max_advance_cents).')
ON CONFLICT (key) DO NOTHING;

-- ── tabelas ────────────────────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.favor_taxa_aceites (
  user_id uuid PRIMARY KEY, pct numeric NOT NULL, min_cents integer NOT NULL, em timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.favor_taxa_aceites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.favor_taxa_aceites FROM anon, authenticated;

CREATE TABLE IF NOT EXISTS public.favor_compras (
  pedido_id text PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  user_id uuid NOT NULL,
  taxa_pct numeric NOT NULL DEFAULT 0 CHECK (taxa_pct >= 0 AND taxa_pct <= 0.25),
  taxa_min_cents integer NOT NULL DEFAULT 0 CHECK (taxa_min_cents BETWEEN 0 AND 1000),
  compra_cents integer CHECK (compra_cents > 0),
  taxa_cents integer NOT NULL DEFAULT 0 CHECK (taxa_cents >= 0),
  falta_cents integer NOT NULL DEFAULT 0 CHECK (falta_cents >= 0),
  devolver_cents integer NOT NULL DEFAULT 0 CHECK (devolver_cents >= 0),
  talao_path text,
  metodo text CHECK (metodo IN ('card','mbway','cash')),
  estado text NOT NULL DEFAULT 'por_comprar' CHECK (estado IN
    ('por_comprar','por_pagar','a_pagar','dinheiro','pago','sem_diferenca','a_devolver','devolvido')),
  payment_intent_id text, refund_id text, erro text,
  criado_em timestamptz NOT NULL DEFAULT now(), comprado_em timestamptz, pago_em timestamptz,
  atualizado_em timestamptz NOT NULL DEFAULT now());
ALTER TABLE public.favor_compras ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.favor_compras FROM anon, authenticated;
GRANT SELECT ON public.favor_compras TO authenticated;
DROP POLICY IF EXISTS favor_compras_ler ON public.favor_compras;
CREATE POLICY favor_compras_ler ON public.favor_compras FOR SELECT TO authenticated USING (
  user_id = (SELECT auth.uid()) OR public.is_admin() OR EXISTS (
    SELECT 1 FROM public.orders o WHERE o.id = favor_compras.pedido_id AND (
      o.assigned_driver_id = (SELECT auth.uid())::text OR o.assigned_driver_id IN (
        SELECT d.id::text FROM public.drivers d WHERE d.user_id = (SELECT auth.uid())))));
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_publication_tables WHERE pubname='supabase_realtime' AND tablename='favor_compras') THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.favor_compras; END IF; END $$;

-- ── ajudas ─────────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._favor_compra_v2_ligado() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $f$ SELECT COALESCE((SELECT value #>> '{}' FROM public.platform_settings WHERE key = 'favor_compra_v2'), 'false') = 'true' $f$;

CREATE OR REPLACE FUNCTION public._favor_taxa_compra(p_pct numeric, p_min integer, p_compra integer) RETURNS integer LANGUAGE sql IMMUTABLE SET search_path TO 'public'
AS $f$ SELECT CASE WHEN COALESCE(p_pct,0) <= 0 OR COALESCE(p_compra,0) <= 0 THEN 0
                   ELSE GREATEST(COALESCE(p_min,0), ROUND(p_compra * p_pct)::int) END $f$;

-- O cliente viu a taxa no formulário e carregou em continuar.
CREATE OR REPLACE FUNCTION public.cliente_favor_aceitar_taxa() RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE v_pct numeric; v_min integer;
BEGIN
  IF auth.uid() IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'auth_required'); END IF;
  IF NOT public._favor_compra_v2_ligado() THEN RETURN jsonb_build_object('ok', true, 'ligado', false); END IF;
  SELECT (value #>> '{}')::numeric INTO v_pct FROM public.platform_settings WHERE key = 'errand_purchase_fee_pct';
  SELECT (value #>> '{}')::int INTO v_min FROM public.platform_settings WHERE key = 'errand_purchase_fee_min_cents';
  INSERT INTO public.favor_taxa_aceites (user_id, pct, min_cents) VALUES (auth.uid(), COALESCE(v_pct,0), COALESCE(v_min,0))
  ON CONFLICT (user_id) DO UPDATE SET pct = EXCLUDED.pct, min_cents = EXCLUDED.min_cents, em = now();
  RETURN jsonb_build_object('ok', true, 'ligado', true, 'pct', COALESCE(v_pct,0), 'min_cents', COALESCE(v_min,0));
END $f$;

CREATE OR REPLACE FUNCTION public._favor_compra_nasce() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE a public.favor_taxa_aceites;
BEGIN
  IF NEW.service_type IS DISTINCT FROM 'errand' OR NEW.user_id IS NULL OR NOT public._favor_compra_v2_ligado() THEN RETURN NEW; END IF;
  SELECT * INTO a FROM public.favor_taxa_aceites WHERE user_id = NEW.user_id AND em > now() - interval '2 hours';
  INSERT INTO public.favor_compras (pedido_id, user_id, taxa_pct, taxa_min_cents)
  VALUES (NEW.id, NEW.user_id, CASE WHEN COALESCE(NEW.errand_has_purchase,false) THEN COALESCE(a.pct,0) ELSE 0 END,
                               CASE WHEN COALESCE(NEW.errand_has_purchase,false) THEN COALESCE(a.min_cents,0) ELSE 0 END)
  ON CONFLICT (pedido_id) DO NOTHING;
  DELETE FROM public.favor_taxa_aceites WHERE user_id = NEW.user_id;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING '_favor_compra_nasce: %', SQLERRM; RETURN NEW;  -- nunca impede o pedido de nascer
END $f$;
DROP TRIGGER IF EXISTS trg_zz_favor_compra_nasce ON public.orders;
CREATE TRIGGER trg_zz_favor_compra_nasce AFTER INSERT ON public.orders FOR EACH ROW WHEN (NEW.service_type = 'errand') EXECUTE FUNCTION public._favor_compra_nasce();

-- ── o estafeta descobre na loja que é preciso pagar (o cliente disse "só um recado") ────────────
CREATE OR REPLACE FUNCTION public.estafeta_favor_houve_compra(p_order_id text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE v_uid uuid := auth.uid(); o record;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'auth_required'); END IF;
  IF NOT public._favor_compra_v2_ligado() THEN RETURN jsonb_build_object('ok', false, 'error', 'desligado'); END IF;
  SELECT id, user_id, service_type, status, assigned_driver_id, is_purchase_finalized, errand_has_purchase INTO o
    FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND OR o.service_type IS DISTINCT FROM 'errand' THEN RETURN jsonb_build_object('ok', false, 'error', 'pedido_nao_encontrado'); END IF;
  IF NOT COALESCE(o.assigned_driver_id = v_uid::text OR o.assigned_driver_id IN (SELECT d.id::text FROM public.drivers d WHERE d.user_id = v_uid), false) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_o_teu_pedido'); END IF;
  IF o.status NOT IN ('driverAccepted','pickedUp','onTheWay') THEN RETURN jsonb_build_object('ok', false, 'error', 'pedido_fechado'); END IF;
  IF COALESCE(o.is_purchase_finalized,false) THEN RETURN jsonb_build_object('ok', false, 'error', 'compra_ja_fechada'); END IF;
  UPDATE public.orders SET errand_has_purchase = true, errand_passo = 1 WHERE id = p_order_id;
  INSERT INTO public.favor_compras (pedido_id, user_id) VALUES (o.id, o.user_id) ON CONFLICT (pedido_id) DO NOTHING;
  RETURN jsonb_build_object('ok', true);
END $f$;

-- ── a compra fechou: quanto falta, e avisa o cliente ───────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._favor_compra_edge(p_order_id text, p_action text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','net'
AS $f$
DECLARE v_url text; v_key text;
BEGIN
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url';
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  PERFORM net.http_post(url := v_url || '/functions/v1/favor-pagar-compra',
    headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
    body := jsonb_build_object('action', p_action, 'order_id', p_order_id), timeout_milliseconds := 30000);
END $f$;

CREATE OR REPLACE FUNCTION public._favor_compra_avisar(p_order_id text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE c public.favor_compras;
BEGIN
  SELECT * INTO c FROM public.favor_compras WHERE pedido_id = p_order_id;
  IF c.estado NOT IN ('por_pagar','a_pagar') THEN RETURN; END IF;
  PERFORM public._favor_avisar_cliente(p_order_id,
    'O estafeta já fez a tua compra: ' || public._eur(c.falta_cents) || ' a pagar',
    'O talão é de ' || public._eur(c.compra_cents)
      || CASE WHEN c.taxa_cents > 0 THEN ' e a taxa de compra é ' || public._eur(c.taxa_cents) ELSE '' END
      || '. Confere o talão na app e escolhe: cartão, MB Way ou dinheiro na entrega.', 60);
END $f$;

CREATE OR REPLACE FUNCTION public._favor_compra_comprada(p_order_id text, p_compra integer, p_taxa integer, p_talao text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE o record; v_falta integer; v_estado text; v_casa boolean;
BEGIN
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  v_casa := o.payment_method = 'cash' AND COALESCE(o.errand_home_stop,false) AND o.errand_home_stop_reason = 'dinheiro';
  v_falta := CASE WHEN o.payment_method = 'cash' THEN ROUND(COALESCE(o.cash_total_due,0) * 100)::int + COALESCE(o.debt_collected_cents,0)
                  ELSE public._favor_diferenca_devida(p_order_id) END;
  -- menos de 0,50 € não se consegue cobrar online: a Bora perdoa. Dinheiro levantado em casa: acerto de sempre.
  v_estado := CASE WHEN v_casa THEN 'sem_diferenca' WHEN v_falta >= 50 THEN 'por_pagar' WHEN v_falta < 0 THEN 'a_devolver' ELSE 'sem_diferenca' END;
  INSERT INTO public.favor_compras AS f (pedido_id, user_id, compra_cents, taxa_cents, falta_cents, devolver_cents, talao_path, estado, comprado_em)
  VALUES (p_order_id, o.user_id, p_compra, p_taxa, GREATEST(v_falta,0), GREATEST(-v_falta,0), p_talao, v_estado, now())
  ON CONFLICT (pedido_id) DO UPDATE SET compra_cents = EXCLUDED.compra_cents, taxa_cents = EXCLUDED.taxa_cents, falta_cents = EXCLUDED.falta_cents,
    devolver_cents = EXCLUDED.devolver_cents, talao_path = EXCLUDED.talao_path, estado = EXCLUDED.estado, comprado_em = now(), atualizado_em = now(), erro = NULL;
  IF v_estado = 'por_pagar' THEN PERFORM public._favor_compra_avisar(p_order_id);
  ELSIF v_estado = 'a_devolver' THEN PERFORM public._favor_compra_edge(p_order_id, 'devolver'); END IF;
  -- já está tudo pago pelo cliente: o reembolso ao estafeta pode seguir
  IF v_estado IN ('sem_diferenca','a_devolver') AND o.payment_method <> 'cash' THEN PERFORM public._favor_compra_pedir_reembolso(p_order_id); END IF;
END $f$;

CREATE OR REPLACE FUNCTION public._favor_compra_pedir_reembolso(p_order_id text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public','net'
AS $f$
DECLARE v_url text; v_key text; v_drv text; v_cents integer;
BEGIN
  SELECT o.assigned_driver_id, COALESCE(r.reimbursement_amount_cents, r.driver_typed_total_cents) INTO v_drv, v_cents
    FROM public.orders o JOIN public.order_receipts_v2 r ON r.order_id = o.id WHERE o.id = p_order_id AND r.reimbursement_status = 'pending_admin';
  IF v_drv IS NULL THEN RETURN; END IF;
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url';
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key';
  IF v_url IS NULL OR v_key IS NULL THEN RETURN; END IF;
  PERFORM net.http_post(url := v_url || '/functions/v1/notify-admin-reimbursement',
    headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
    body := jsonb_build_object('order_id', p_order_id, 'driver_id', v_drv, 'amount_cents', v_cents, 'dispute', false));
END $f$;

-- ── pago online ────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._favor_compra_paga(p_order_id text, p_pi text, p_cents integer, p_metodo text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE c public.favor_compras; o record;
BEGIN
  SELECT * INTO c FROM public.favor_compras WHERE pedido_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN; END IF;
  IF c.estado = 'pago' THEN
    IF c.metodo = 'cash' OR c.payment_intent_id IS DISTINCT FROM p_pi THEN
      PERFORM public.notify_admin_event('favor_pago_duas_vezes', 'high', 'Favor ' || left(p_order_id,8) || ': entrou um pagamento de ' || public._eur(p_cents)
        || ' e a compra já estava paga. Devolver ao cliente.', 'order', p_order_id, jsonb_build_object('payment_intent_id', p_pi, 'cents', p_cents), '/admin/orders/' || p_order_id);
    END IF;
    RETURN;
  END IF;
  UPDATE public.favor_compras SET estado = 'pago', metodo = CASE WHEN p_metodo = 'mbway' THEN 'mbway' ELSE 'card' END,
         payment_intent_id = p_pi, pago_em = now(), atualizado_em = now(), erro = NULL WHERE pedido_id = p_order_id;
  SELECT id, payment_method INTO o FROM public.orders WHERE id = p_order_id;
  -- Favor pedido "em dinheiro" que afinal foi pago online: deixa de haver dinheiro à porta e a compra passa a reembolso.
  IF o.payment_method = 'cash' THEN
    PERFORM set_config('app.financial_bypass', 'true', true);
    UPDATE public.orders SET payment_method = CASE WHEN p_metodo = 'mbway' THEN 'mbway' ELSE 'card' END, payment_status = 'paid',
           payment_intent_id = p_pi, stripe_account = 'empresa', cash_total_due = 0 WHERE id = p_order_id;
    UPDATE public.order_receipts_v2 SET reimbursement_status = 'pending_admin' WHERE order_id = p_order_id AND reimbursement_status = 'cash_settled';
  END IF;
  PERFORM public._favor_compra_pedir_reembolso(p_order_id);
END $f$;

-- ── dinheiro ───────────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._favor_compra_escolheu_dinheiro(p_order_id text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE c public.favor_compras;
BEGIN
  SELECT * INTO c FROM public.favor_compras WHERE pedido_id = p_order_id FOR UPDATE;
  IF NOT FOUND OR c.estado NOT IN ('por_pagar','a_pagar','dinheiro') THEN RETURN jsonb_build_object('ok', false, 'error', 'nada_a_pagar', 'estado', c.estado); END IF;
  UPDATE public.favor_compras SET estado = 'dinheiro', metodo = 'cash', atualizado_em = now() WHERE pedido_id = p_order_id;
  IF c.estado <> 'dinheiro' THEN
    PERFORM public._favor_avisar_estafeta(p_order_id, 'Recebe ' || public._eur(c.falta_cents) || ' em dinheiro',
      'O cliente escolheu pagar em dinheiro na entrega: ' || public._eur(c.falta_cents) || '.');
  END IF;
  RETURN jsonb_build_object('ok', true, 'estado', 'dinheiro', 'falta_cents', c.falta_cents);
END $f$;

CREATE OR REPLACE FUNCTION public._favor_compra_dinheiro_recebido(p_order_id text, p_quem text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE c public.favor_compras; o record; v_drv uuid; v_resto integer;
BEGIN
  SELECT * INTO c FROM public.favor_compras WHERE pedido_id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'error', 'sem_compra'); END IF;
  IF c.estado = 'pago' THEN RETURN jsonb_build_object('ok', true, 'estado', 'pago', 'ja_pago', true, 'metodo', c.metodo); END IF;
  IF c.estado NOT IN ('por_pagar','a_pagar','dinheiro') THEN RETURN jsonb_build_object('ok', false, 'error', 'nada_a_pagar', 'estado', c.estado); END IF;
  SELECT id, payment_method, assigned_driver_id, extra_charge_settled_at INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  UPDATE public.favor_compras SET estado = 'pago', metodo = 'cash', pago_em = now(), atualizado_em = now(), erro = NULL WHERE pedido_id = p_order_id;
  -- Favor já pedido em dinheiro: o acerto do estafeta é o de sempre (cash_total_due), não se mexe em mais nada.
  IF o.payment_method <> 'cash' THEN
    PERFORM set_config('app.financial_bypass', 'true', true);
    UPDATE public.orders SET extra_charge_amount = c.falta_cents / 100.0, extra_charge_settled_at = now(), extra_charge_settled_via = 'dinheiro_estafeta'
     WHERE id = p_order_id AND extra_charge_settled_at IS NULL;
    -- O estafeta ficou com o dinheiro na mão: paga-se da compra que adiantou; o que sobra (taxa) é da Bora.
    v_resto := c.compra_cents - c.falta_cents;
    IF v_resto > 0 THEN
      UPDATE public.order_receipts_v2 SET reimbursement_amount_cents = v_resto WHERE order_id = p_order_id AND reimbursement_status = 'pending_admin';
      PERFORM public._favor_compra_pedir_reembolso(p_order_id);
    ELSE
      UPDATE public.order_receipts_v2 SET reimbursement_status = 'cash_settled', reimbursement_method = 'cash', reimbursement_processed_at = now()
       WHERE order_id = p_order_id AND reimbursement_status = 'pending_admin';
      IF v_resto < 0 THEN
        SELECT d.user_id INTO v_drv FROM public.drivers d WHERE d.user_id::text = o.assigned_driver_id OR d.id::text = o.assigned_driver_id LIMIT 1;
        IF v_drv IS NOT NULL THEN
          INSERT INTO public.wallet_transactions (user_id, amount_cents, kind, reason, related_order_id, idempotency_key)
          VALUES (v_drv, v_resto, 'adjustment', 'Favor pago em dinheiro: parte da Bora que recebeste do cliente', p_order_id, 'favor_dinheiro_' || p_order_id)
          ON CONFLICT (idempotency_key) DO NOTHING;
        END IF;
      END IF;
    END IF;
  END IF;
  INSERT INTO public.admin_notifications (event_type, severity, entity_type, entity_id, summary, payload)
  VALUES ('favor_compra_dinheiro', 'low', 'order', p_order_id, 'Favor ' || left(p_order_id,8) || ': compra paga em dinheiro, ' || public._eur(c.falta_cents) || ' (' || p_quem || ')',
          jsonb_build_object('falta_cents', c.falta_cents, 'compra_cents', c.compra_cents, 'taxa_cents', c.taxa_cents, 'quem', p_quem));
  RETURN jsonb_build_object('ok', true, 'estado', 'pago', 'metodo', 'cash', 'recebido_cents', c.falta_cents);
END $f$;

-- ── entregue sem pagar: o admin sabe logo ──────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._favor_compra_na_entrega() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $f$
DECLARE c public.favor_compras;
BEGIN
  SELECT * INTO c FROM public.favor_compras WHERE pedido_id = NEW.id;
  IF NOT FOUND OR c.estado NOT IN ('por_pagar','a_pagar','dinheiro') THEN RETURN NEW; END IF;
  IF NEW.payment_method = 'cash' THEN
    UPDATE public.favor_compras SET estado = 'pago', metodo = 'cash', pago_em = now(), atualizado_em = now() WHERE pedido_id = NEW.id;
  ELSE
    PERFORM public.notify_admin_event('favor_entregue_sem_pagar', 'high', 'Favor ' || left(NEW.id,8) || ' entregue e a compra de ' || public._eur(c.falta_cents)
      || ' ainda não está paga.', 'order', NEW.id, jsonb_build_object('falta_cents', c.falta_cents, 'estado', c.estado), '/admin/orders/' || NEW.id);
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN RAISE WARNING '_favor_compra_na_entrega: %', SQLERRM; RETURN NEW;
END $f$;
DROP TRIGGER IF EXISTS trg_zz_favor_compra_na_entrega ON public.orders;
CREATE TRIGGER trg_zz_favor_compra_na_entrega AFTER UPDATE OF status ON public.orders FOR EACH ROW
  WHEN (NEW.service_type = 'errand' AND NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM 'delivered') EXECUTE FUNCTION public._favor_compra_na_entrega();

-- ── remendos nas funções de dinheiro que já existem (falha se o texto não for o esperado) ───────
CREATE OR REPLACE FUNCTION pg_temp.remendar(p_fn regprocedure, p_pares text[][]) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE d text := pg_get_functiondef(p_fn); i int; n int;
BEGIN
  FOR i IN 1 .. array_length(p_pares, 1) LOOP
    n := (length(d) - length(replace(d, p_pares[i][1], ''))) / length(p_pares[i][1]);
    IF n <> 1 THEN RAISE EXCEPTION 'remendo % em %: o texto aparece % vezes', i, p_fn, n; END IF;
    d := replace(d, p_pares[i][1], p_pares[i][2]);
  END LOOP;
  EXECUTE d;
END $f$;

SELECT pg_temp.remendar('public.finalize_errand_purchase(text,integer,text)'::regprocedure, ARRAY[
  ARRAY['  v_txt                 text;', E'  v_txt                 text;\n  v_v2                  boolean := public._favor_compra_v2_ligado();  -- 31/12/2026 favor_compra_v2\n  v_fc                  public.favor_compras;\n  v_taxa                integer := 0;\n  v_taxa_ant            integer := 0;'],
  ARRAY['  v_final_total_eur := COALESCE(v_order.delivery_fee, 0) + (p_driver_typed_total_cents / 100.0);',
        E'  v_final_total_eur := COALESCE(v_order.delivery_fee, 0) + (p_driver_typed_total_cents / 100.0);\n  IF v_v2 THEN  -- taxa de compra, igual em todos os meios de pagamento e só se o cliente a aceitou ao pedir\n    SELECT * INTO v_fc FROM public.favor_compras WHERE pedido_id = p_order_id FOR UPDATE;\n    v_taxa_ant := COALESCE(v_fc.taxa_cents, 0);\n    v_taxa := public._favor_taxa_compra(v_fc.taxa_pct, v_fc.taxa_min_cents, p_driver_typed_total_cents);\n    v_final_total_eur := v_final_total_eur + v_taxa / 100.0;\n  END IF;'],
  ARRAY['  IF v_order.payment_method = ''mbway'' AND v_charge_extra_cents > 0 THEN', '  IF v_order.payment_method = ''mbway'' AND v_charge_extra_cents > 0 AND NOT v_v2 THEN'],
  ARRAY[E'  PERFORM set_config(''app.financial_bypass'', ''true'', true);\n\n  UPDATE public.orders SET\n    final_total = v_final_total_eur,',
        E'  IF v_v2 THEN v_dispute := false; END IF;  -- o cliente confere o talão e paga na app\n\n  PERFORM set_config(''app.financial_bypass'', ''true'', true);\n\n  UPDATE public.orders SET\n    platform_commission = COALESCE(platform_commission, 0) + (v_taxa - v_taxa_ant) / 100.0,\n    final_total = v_final_total_eur,'],
  ARRAY[E'    IF v_order.payment_method IN (''card'',''stripe'',''mbway'') THEN\n      BEGIN', E'    IF v_order.payment_method IN (''card'',''stripe'',''mbway'') AND NOT v_v2 THEN\n      BEGIN'],
  ARRAY['    IF v_consent_ok AND v_charge_extra_cents > 0 AND NOT v_mbway_pedido THEN', '    IF v_consent_ok AND v_charge_extra_cents > 0 AND NOT v_mbway_pedido AND NOT v_v2 THEN'],
  ARRAY[E'  RETURN jsonb_build_object(\n    ''success'', true,', E'  IF v_v2 THEN\n    PERFORM public._favor_compra_comprada(p_order_id, p_driver_typed_total_cents, v_taxa, p_receipt_photo_url);\n  END IF;\n\n  RETURN jsonb_build_object(\n    ''success'', true,']
]);

SELECT pg_temp.remendar('public._create_order_core(jsonb)'::regprocedure, ARRAY[
  ARRAY['      IF v_e_has_purchase AND NOT v_e_home_stop AND v_e_est_cents > v_e_max_adv THEN',
        E'      -- 31/12/2026: pago com cartão ou MB Way o cliente já pagou a compra: não é preciso ir a casa buscar dinheiro.\n      IF v_payment_method IN (''card'',''mbway'') AND public._favor_compra_v2_ligado() THEN\n        v_e_max_adv := GREATEST(v_e_max_adv, COALESCE((SELECT (value #>> ''{}'')::int FROM platform_settings WHERE key = ''errand_max_advance_online_cents''), v_e_max_adv));\n      END IF;\n      IF v_e_has_purchase AND NOT v_e_home_stop AND v_e_est_cents > v_e_max_adv THEN']
]);

SELECT pg_temp.remendar('public._recibo_pedido(text)'::regprocedure, ARRAY[
  ARRAY[E'                                               ''valor_cents'', ROUND(COALESCE(o.delivery_fee, 0) * 100)::int);\n  ELSE',
        E'                                               ''valor_cents'', ROUND(COALESCE(o.delivery_fee, 0) * 100)::int);\n    v_d := (SELECT f.taxa_cents FROM public.favor_compras f WHERE f.pedido_id = o.id);  -- 31/12/2026\n    IF COALESCE(v_d, 0) > 0 THEN\n      v_linhas := v_linhas || jsonb_build_object(''nome'', ''Taxa de compra'', ''valor_cents'', v_d);\n    END IF;\n  ELSE']
]);

SELECT pg_temp.remendar('public.favor_diferenca_resultado(text,text,integer,boolean,text)'::regprocedure, ARRAY[
  ARRAY[E'BEGIN\n  SELECT id, user_id, service_type, assigned_driver_id,', E'  v_met    text;  -- 31/12/2026: ''card'' ou ''mbway'' quando o pedido vem de favor-pagar-compra\nBEGIN\n  SELECT id, user_id, service_type, assigned_driver_id,'],
  ARRAY['  SELECT d.user_id INTO v_drv FROM public.drivers d', E'  v_met := NULLIF(split_part(v_row.quem_pediu, '':'', 2), '''');\n  IF NOT p_pago AND v_met IS NOT NULL THEN\n    -- o cliente está a ver o ecrã de pagamento: volta a poder escolher, sem avisos a mais\n    UPDATE public.favor_compras SET estado = ''por_pagar'', erro = v_estado, atualizado_em = now()\n     WHERE pedido_id = p_pedido AND estado = ''a_pagar'' AND payment_intent_id = p_payment_intent_id;\n    RETURN jsonb_build_object(''ok'', true, ''estado'', v_estado);\n  END IF;\n\n  SELECT d.user_id INTO v_drv FROM public.drivers d'],
  ARRAY['             extra_charge_settled_via = ''mbway_diferenca'',', '             extra_charge_settled_via = CASE WHEN v_met = ''card'' THEN ''cartao_app'' ELSE ''mbway_diferenca'' END,'],
  ARRAY[E'    IF v_drv IS NOT NULL THEN\n      BEGIN\n        PERFORM public._push_in_app_notification(v_drv, ''errand_extra_pago'',', E'    PERFORM public._favor_compra_paga(p_pedido, p_payment_intent_id, p_valor_cents, COALESCE(v_met, ''mbway''));\n    IF v_drv IS NOT NULL THEN\n      BEGIN\n        PERFORM public._push_in_app_notification(v_drv, ''errand_extra_pago'','],
  ARRAY['''O cliente pagou a diferença'', ''Recebemos '' || v_eur || '' € por MB Way. Podes seguir com o Favor.''', '''O cliente já pagou a compra'', ''Recebemos '' || v_eur || '' € na app. Podes entregar.'''],
  ARRAY[''': o cliente pagou a diferença de '' || v_eur || '' € por MB Way''', ''': o cliente pagou a compra, '' || v_eur || '' € ('' || COALESCE(v_met, ''mbway'') || '')''']
]);

-- ── permissões ─────────────────────────────────────────────────────────────────────────────────
DO $$ DECLARE f text; BEGIN
  FOREACH f IN ARRAY ARRAY['_favor_compra_v2_ligado()','_favor_taxa_compra(numeric,integer,integer)','_favor_compra_nasce()','_favor_compra_edge(text,text)','_favor_compra_avisar(text)',
    '_favor_compra_comprada(text,integer,integer,text)','_favor_compra_pedir_reembolso(text)','_favor_compra_paga(text,text,integer,text)','_favor_compra_escolheu_dinheiro(text)',
    '_favor_compra_dinheiro_recebido(text,text)','_favor_compra_na_entrega()'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY['cliente_favor_aceitar_taxa()','estafeta_favor_houve_compra(text)'] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO authenticated, service_role', f);
  END LOOP; END $$;
