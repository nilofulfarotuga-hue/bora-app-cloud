-- Ensaio do B4 (Postgres de ensaio, nunca produção). Corre depois de ensaio_00_esqueleto.sql,
-- das duas PROPOSTAS do relatório e do cartão e de ensaio_01_provas.sql.
-- compute_partner_weekly_settlement é a de PRODUÇÃO, letra a letra (05/12/2026); post_order_to_ledger é a de
-- produção sem os ramos que aqui não entram (loja pelo nome, embalagem, Volta) — as linhas do dinheiro são iguais;
-- _create_order_core e quote_order_pricing são versões curtas com as MESMAS linhas-âncora e a
-- mesma conta do valor a cobrar, para o remendo da migração B4 se aplicar como em produção.
\set ON_ERROR_STOP 1
ALTER TABLE public.orders
  ADD COLUMN payment_status text, ADD COLUMN payment_method text, ADD COLUMN takeaway_picked_up_at timestamptz,
  ADD COLUMN partner_commission_visible numeric, ADD COLUMN final_total numeric, ADD COLUMN total numeric,
  ADD COLUMN price numeric, ADD COLUMN is_purchase_finalized boolean, ADD COLUMN final_purchase_value numeric,
  ADD COLUMN wallet_applied_cents int, ADD COLUMN tokens_applied_value_cents int, ADD COLUMN menu_credit_applied_cents int,
  ADD COLUMN cash_total_due numeric, ADD COLUMN debt_collected_cents int, ADD COLUMN driver_earnings numeric,
  ADD COLUMN assigned_driver_id text, ADD COLUMN vendor_name text, ADD COLUMN platform_commission numeric,
  ADD COLUMN bag_fee numeric, ADD COLUMN deposit_cents int, ADD COLUMN deposit_ajuste_cents int;
ALTER TABLE public.partner_weekly_settlements
  ADD COLUMN gross_sales numeric, ADD COLUMN commission_total numeric, ADD COLUMN deposit_volta_total numeric,
  ADD COLUMN pago_em_mao_na_recolha numeric, ADD COLUMN comissao_extra numeric, ADD COLUMN comissao_extra_receitas numeric;
ALTER TABLE public.partner_weekly_settlements ADD CONSTRAINT pws_uq UNIQUE (partner_id, week_start_at);
CREATE TABLE public.ledger_entries (
  id uuid primary key default gen_random_uuid(), user_id text, user_type text, order_id uuid, amount numeric(12,2),
  type text, reference text, created_at timestamptz default now(),
  CONSTRAINT ledger_entries_amount_check CHECK (amount <> 0),
  CONSTRAINT ledger_entries_type_check CHECK (type = ANY (ARRAY['earning','cash_adjustment','commission','payout','deposit_volta','embalagem'])),
  CONSTRAINT ledger_entries_user_type_check CHECK (user_type = ANY (ARRAY['driver','restaurant','platform'])),
  CONSTRAINT ux_ledger_idempotency UNIQUE NULLS NOT DISTINCT (order_id, user_id, type, reference));
CREATE TABLE public.pedidos_prescricao (restaurant_id text, valor_medicamentos_cents int, created_at timestamptz, estado text, is_demo boolean, entregue_em timestamptz);
CREATE FUNCTION public._is_admin(u uuid) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;
CREATE FUNCTION public._comissao_extra_pct(r text, t timestamptz) RETURNS numeric LANGUAGE sql AS $$ SELECT 0::numeric $$;
CREATE FUNCTION public.partner_store_share(v numeric, r text DEFAULT NULL) RETURNS numeric LANGUAGE sql AS $$ SELECT ROUND(v * 0.85, 2) $$;
CREATE FUNCTION public.order_driver_reimbursement(o text) RETURNS numeric LANGUAGE sql AS $$ SELECT 0::numeric $$;
CREATE FUNCTION public.e_embalagem_da_loja(r text, b numeric) RETURNS boolean LANGUAGE sql AS $$ SELECT false $$;

DROP FUNCTION public.compute_partner_weekly_settlement(text, timestamptz, boolean);
CREATE OR REPLACE FUNCTION public.compute_partner_weekly_settlement(p_partner_id text, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_caller uuid := auth.uid();
  v_bounds record;
  v_total_orders int := 0;
  v_gross numeric := 0;
  v_share numeric := 0;
  v_cash_partner numeric := 0;
  v_pago_recolha numeric := 0; -- 10/11/2026 pagar-na-loja: estafeta pagou a loja em mao na recolha
  v_commission numeric := 0;
  v_net numeric := 0;
  v_deposit numeric := 0;   -- 09/11/2026 Volta
  v_embalagem numeric := 0; -- 23/11/2026 embalagem da loja
  v_extra numeric := 0;     -- 14/11/2026 farmacias: comissao extra das vendas na app depois da data de inicio
  v_receitas numeric := 0;  -- 14/11/2026 farmacias: valor dos medicamentos das receitas/pedidos especiais entregues
  v_extra_receitas numeric := 0;
  v_direction text;
  v_id uuid;
BEGIN
  IF v_caller IS NOT NULL AND NOT public._is_admin(v_caller) THEN
    IF NOT EXISTS (SELECT 1 FROM public.restaurants r
                    WHERE r.id = p_partner_id
                      AND COALESCE(r.user_id, r.user_) = v_caller) THEN
      RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
    END IF;
  END IF;

  SELECT * INTO v_bounds FROM public.driver_settlement_week_bounds(
    COALESCE(p_week_start, now())
  );

  SELECT
    COUNT(*),
    COALESCE(SUM(COALESCE(o.subtotal, 0) + CASE WHEN public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id) THEN COALESCE(o.partner_commission_visible, 0) ELSE 0 END), 0),
    COALESCE(SUM(ls.share), 0),
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND (o.takeaway_picked_up_at IS NOT NULL OR public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id))
                  THEN COALESCE(o.final_total, o.total, o.price, 0)
                  ELSE 0 END), 0),
    -- 10/11/2026 pagar-na-loja: pedido de app a dinheiro em loja parceira em que o estafeta
    -- pagou a loja na recolha. A loja ja recebeu este valor em mao.
    COALESCE(SUM(CASE WHEN o.payment_method = 'cash'
                       AND COALESCE(o.is_partner_store, false)
                       AND COALESCE(o.is_purchase_finalized, false)
                       AND o.takeaway_picked_up_at IS NULL
                       AND NOT public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id)
                  THEN COALESCE(o.final_purchase_value, 0)
                  ELSE 0 END), 0),
    -- 14/11/2026 farmacias (AUTORIZO do Danilo): comissao extra (ex.: 10 %) sobre a parte da loja, so nos
    -- pedidos criados a partir de restaurants.partner_extra_commission_starts_at. Lojas sem % ou sem data: 0.
    COALESCE(ROUND(SUM(COALESCE(ls.share, 0) * public._comissao_extra_pct(o.restaurant_id, o.created_at)), 2), 0)
  INTO v_total_orders, v_gross, v_share, v_cash_partner, v_pago_recolha, v_extra
  FROM public.orders o
  LEFT JOIN LATERAL (
    SELECT SUM(le.amount) AS share
    FROM public.ledger_entries le
    WHERE le.order_id::text = o.id
      AND le.user_type = 'restaurant'
      AND le.type = 'earning'
  ) ls ON true
  WHERE o.restaurant_id = p_partner_id
    AND o.status = 'delivered'
    AND o.delivered_at >= v_bounds.week_start
    AND o.delivered_at <= v_bounds.week_end;

  v_cash_partner := ROUND(v_cash_partner + v_pago_recolha, 2);
  -- A comissao extra sai da parte da loja (a loja ja recebeu ou vai receber 100 %; fica a dever a diferenca).
  v_share := ROUND(v_share - v_extra, 2);
  v_commission := ROUND(v_gross - v_share, 2);

  -- 14/11/2026 farmacias: receitas e pedidos especiais (Favor) entregues na semana. O estafeta paga os
  -- medicamentos na farmacia (a farmacia ja recebeu); depois da data de inicio a farmacia deve os 10 %.
  SELECT COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0)) / 100.0, 2), 0),
         COALESCE(ROUND(SUM(COALESCE(pp.valor_medicamentos_cents, 0) / 100.0
                            * public._comissao_extra_pct(pp.restaurant_id, pp.created_at)), 2), 0)
    INTO v_receitas, v_extra_receitas
    FROM public.pedidos_prescricao pp
   WHERE pp.restaurant_id = p_partner_id
     AND pp.estado = 'entregue'
     AND NOT COALESCE(pp.is_demo, false)
     AND pp.entregue_em >= v_bounds.week_start
     AND pp.entregue_em <= v_bounds.week_end;
  v_commission := ROUND(v_commission + v_extra_receitas, 2);

  -- 09/11/2026 Volta: depositos dos pedidos da semana, 100 % do parceiro, a parte da comissao.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_deposit
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'deposit_volta'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  -- 23/11/2026 embalagem da loja: 100 % da loja, à parte da comissão.
  SELECT COALESCE(SUM(le.amount), 0) INTO v_embalagem
    FROM public.ledger_entries le
    JOIN public.orders o ON o.id = le.order_id::text
   WHERE le.user_type = 'restaurant' AND le.type = 'embalagem'
     AND o.restaurant_id = p_partner_id
     AND o.status = 'delivered'
     AND o.delivered_at >= v_bounds.week_start
     AND o.delivered_at <= v_bounds.week_end;
  v_net := ROUND(v_share + v_deposit + v_embalagem - v_cash_partner - v_extra_receitas, 2);
  v_direction := CASE
    WHEN v_net > 0 THEN 'bora_pays_partner'
    WHEN v_net < 0 THEN 'partner_pays_bora'
    ELSE 'zero'
  END;

  IF p_persist THEN
    INSERT INTO public.partner_weekly_settlements (
      partner_id, week_start_at, week_end_at,
      total_orders, gross_sales, commission_total, partner_share,
      cash_kept_by_partner, net_balance, direction, status, deposit_volta_total,
      pago_em_mao_na_recolha, comissao_extra, comissao_extra_receitas, embalagem_total
    ) VALUES (
      p_partner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_orders, v_gross, v_commission, v_share,
      v_cash_partner, v_net, v_direction, 'pending', v_deposit,
      v_pago_recolha, v_extra, v_extra_receitas, v_embalagem
    )
    ON CONFLICT (partner_id, week_start_at) DO UPDATE SET
      total_orders            = EXCLUDED.total_orders,
      gross_sales             = EXCLUDED.gross_sales,
      commission_total        = EXCLUDED.commission_total,
      partner_share           = EXCLUDED.partner_share,
      cash_kept_by_partner    = EXCLUDED.cash_kept_by_partner,
      net_balance             = EXCLUDED.net_balance,
      deposit_volta_total     = EXCLUDED.deposit_volta_total,
      pago_em_mao_na_recolha  = EXCLUDED.pago_em_mao_na_recolha,
      comissao_extra          = EXCLUDED.comissao_extra,
      comissao_extra_receitas = EXCLUDED.comissao_extra_receitas,
      embalagem_total         = EXCLUDED.embalagem_total,
      direction               = EXCLUDED.direction
    WHERE public.partner_weekly_settlements.status NOT IN ('paid','received')
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object(
    'partner_id', p_partner_id,
    'week_start', v_bounds.week_start,
    'week_end', v_bounds.week_end,
    'total_orders', v_total_orders,
    'gross_sales', v_gross,
    'commission_total', v_commission,
    'comissao_extra', v_extra,
    'receitas_valor', v_receitas,
    'comissao_extra_receitas', v_extra_receitas,
    'partner_share', v_share,
    'cash_kept_by_partner', v_cash_partner,
    'pago_em_mao_na_recolha', v_pago_recolha,
    'net_balance', v_net,
    'deposit_volta_total', v_deposit,
    'embalagem_total', v_embalagem,
    'direction', v_direction,
    'settlement_id', v_id,
    'persisted', p_persist
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.post_order_to_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_driver           TEXT;
  v_total            NUMERIC(12, 2);
  v_dep              NUMERIC(12, 2);   -- 09/11/2026 Volta
  v_base             NUMERIC(12, 2);
  v_driver_earn      NUMERIC(12, 2);
  v_reimb            NUMERIC(12, 2);
  v_dinheiro         NUMERIC(12, 2);
  v_cash_adj         NUMERIC(12, 2);
  v_restaurant_earn  NUMERIC(12, 2);
  v_platform_comm    NUMERIC(12, 2);
  v_vendor_ref       TEXT;
  v_is_partner       BOOLEAN;
  v_is_cash          BOOLEAN;
BEGIN
  IF NEW.status IS DISTINCT FROM 'delivered'    THEN RETURN NEW; END IF;
  IF OLD.status = 'delivered'                   THEN RETURN NEW; END IF;
  IF NEW.payment_status IS DISTINCT FROM 'paid' THEN RETURN NEW; END IF;

  v_driver     := NEW.assigned_driver_id;
  v_is_partner := COALESCE(NEW.is_partner_store, false);
  v_is_cash    := (NEW.payment_method = 'cash');
  v_total      := ROUND(COALESCE(NEW.final_total, NEW.price, 0)::NUMERIC, 2);
  v_base       := ROUND(COALESCE(NEW.subtotal, 0)::NUMERIC, 2);

  v_driver_earn := ROUND(COALESCE(NEW.driver_earnings, 0)::NUMERIC, 2);
  IF v_driver IS NOT NULL AND v_driver_earn > 0 THEN
    INSERT INTO public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
    VALUES (v_driver, 'driver', NEW.id::UUID, v_driver_earn, 'earning', 'delivery_earning')
    ON CONFLICT (order_id, user_id, type, reference) DO NOTHING;
  END IF;

  IF v_driver IS NOT NULL AND v_is_cash THEN
    v_reimb    := public.order_driver_reimbursement(NEW.id);
    v_dinheiro := ROUND((COALESCE(NEW.cash_total_due,
                    GREATEST(0, v_total - (COALESCE(NEW.wallet_applied_cents, 0)
                                          + COALESCE(NEW.tokens_applied_value_cents, 0)
                                          + COALESCE(NEW.menu_credit_applied_cents, 0)) / 100.0))
                  + COALESCE(NEW.debt_collected_cents, 0) / 100.0)::NUMERIC, 2);
    v_cash_adj := -ROUND(v_dinheiro - v_driver_earn - v_reimb, 2);
    IF v_cash_adj <> 0 THEN
      INSERT INTO public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
      VALUES (v_driver, 'driver', NEW.id::UUID, v_cash_adj, 'cash_adjustment', 'cash_adjustment')
      ON CONFLICT (order_id, user_id, type, reference) DO NOTHING;
    END IF;
  END IF;

  IF v_is_partner THEN
    v_vendor_ref := NULLIF(NEW.restaurant_id::TEXT, '');
    IF v_vendor_ref IS NULL THEN v_vendor_ref := COALESCE(NEW.vendor_name, 'unknown'); END IF;
    v_restaurant_earn := CASE WHEN public.pedido_parceiro_chamou(NEW.is_partner_store, NEW.order_type, NEW.user_id) THEN v_base ELSE public.partner_store_share(v_base, NEW.restaurant_id::TEXT) END;
    v_platform_comm   := CASE WHEN public.pedido_parceiro_chamou(NEW.is_partner_store, NEW.order_type, NEW.user_id) THEN ROUND(COALESCE(NEW.partner_commission_visible, 0), 2) ELSE ROUND(v_base - v_restaurant_earn, 2) END;
    IF v_restaurant_earn > 0 THEN
      INSERT INTO public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
      VALUES (v_vendor_ref, 'restaurant', NEW.id::UUID, v_restaurant_earn, 'earning', 'partner_share')
      ON CONFLICT (order_id, user_id, type, reference) DO NOTHING;
    END IF;
    IF v_platform_comm > 0 THEN
      INSERT INTO public.ledger_entries (user_id, user_type, order_id, amount, type, reference)
      VALUES ('platform', 'platform', NEW.id::UUID, v_platform_comm, 'commission', 'partner_commission')
      ON CONFLICT (order_id, user_id, type, reference) DO NOTHING;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;
CREATE TRIGGER orders_post_to_ledger AFTER UPDATE OF status ON public.orders FOR EACH ROW
  WHEN (((new.status = 'delivered'::text) AND (new.payment_status = 'paid'::text))) EXECUTE FUNCTION post_order_to_ledger();

-- create_order curto: MESMAS âncoras e a mesma conta do valor a cobrar que o de produção.
CREATE OR REPLACE FUNCTION public._create_order_core(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id            UUID := (p_input->>'user_id')::uuid;
  v_restaurant_id      TEXT := p_input->>'restaurant_id';
  v_credit_result      JSONB;
  v_credit_cents       INTEGER := 0;
  v_is_partner_store   BOOLEAN;
  v_is_takeaway        BOOLEAN := (p_input->>'service_type' = 'takeaway');
  v_subtotal_server    NUMERIC := (p_input->>'subtotal')::numeric;
  v_customer_total     NUMERIC := (p_input->>'customer_total')::numeric;
  v_wallet_cents       INTEGER := COALESCE((p_input->>'wallet_applied_cents')::int, 0);
  v_wallet_eur         NUMERIC;
  v_token_cents        INTEGER := COALESCE((p_input->>'token_discount_cents')::int, 0);
  v_charge_total       NUMERIC;
  v_order_id           TEXT := p_input->>'order_id';
BEGIN
  SELECT COALESCE(is_partner, false) INTO v_is_partner_store FROM public.restaurants WHERE id = v_restaurant_id;
  v_wallet_eur := v_wallet_cents / 100.0;
  v_charge_total := GREATEST(0, v_customer_total - v_wallet_eur - (v_credit_cents / 100.0) - (v_token_cents / 100.0));  -- 14/10/2026: os tokens descontam no valor a cobrar (cartao, MB Way e dinheiro)
  INSERT INTO public.orders (id, restaurant_id, user_id, status, is_partner_store, order_type, subtotal, final_total, price,
                             payment_method, payment_status, wallet_applied_cents, tokens_applied_value_cents,
                             menu_credit_applied_cents, cash_total_due, driver_earnings, assigned_driver_id, created_at)
  VALUES (v_order_id, v_restaurant_id, v_user_id, 'created', v_is_partner_store, 'restaurant', v_subtotal_server,
          v_customer_total, v_customer_total, p_input->>'payment_method', 'paid', v_wallet_cents, v_token_cents,
          v_credit_cents, CASE WHEN p_input->>'payment_method' = 'cash' THEN ROUND(v_charge_total, 2) END,
          (p_input->>'driver_earnings')::numeric, 'estafeta-1', now());
  RETURN jsonb_build_object(
    'order_id', v_order_id,
    'menu_credit_applied_cents', v_credit_cents,
    'charge_total', v_charge_total);
END;
$function$;

-- quote curto: MESMAS âncoras e a mesma conta (total − saldo − tokens) que o de produção.
CREATE OR REPLACE FUNCTION public.quote_order_pricing(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_user_id UUID := auth.uid();
  v_restaurant_id TEXT := p_input->>'restaurant_id';
  v_is_partner_store BOOLEAN;
  v_is_takeaway BOOLEAN := (p_input->>'service_type' = 'takeaway');
  v_subtotal_server NUMERIC := (p_input->>'subtotal')::numeric;
  v_customer_total NUMERIC := (p_input->>'customer_total')::numeric;
  v_charge_total NUMERIC;
  v_include_debt BOOLEAN := false;
  v_token_cents INTEGER := 0;   -- 14/10/2026
  v_token_cap INTEGER;
BEGIN
  SELECT COALESCE(is_partner, false) INTO v_is_partner_store FROM public.restaurants WHERE id = v_restaurant_id;
  v_charge_total := v_customer_total - COALESCE((p_input->>'wallet_applied_cents')::int, 0) / 100.0;
  v_token_cents := GREATEST(0, COALESCE((p_input->>'token_discount_cents')::INTEGER, 0));
  v_charge_total := GREATEST(0, v_charge_total - v_token_cents / 100.0);

  IF v_include_debt THEN
    v_charge_total := v_charge_total;
  END IF;

  RETURN jsonb_build_object(
    'customer_total', v_customer_total,
    'tokens_applied_value_cents', v_token_cents,
    'charge_total', v_charge_total);
END; $function$;
