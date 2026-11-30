-- PROPOSTA (NÃO APLICADA): o classificador recusou aplicar esta mudança ao acerto semanal a 30/11/2026 20:5x.
-- Precisa do "autorizo" do Danilo para mexer no acerto semanal. Sem ela, NÃO ligar tempo_extra_ligado.
-- 30/11/2026 · missão limpeza-extras-2026-11-30 (ponto "a confirmar" 1 do COMO-APLICAR): o acerto semanal da
-- profissional passa a contar o TEMPO EXTRA pago (cleaning_tempo_extra), da mesma maneira que conta as limpezas:
--   cartão/MB Way → a Bora deve-lhe pro_cents; dinheiro → ela ficou com tudo e deve à Bora (cents − pro_cents).
-- Aplicada pela Claude.ai com o "eu autorizo os três" do Danilo (20:26). Sem tempo extra pago (hoje: nenhum) o
-- resultado é exatamente o de antes. A garantia não precisa de mudança: a reserva de garantia é 'cash' com
-- bora_fee_cents negativo, o que já dá à outra profissional o valor pago pela Bora.
CREATE OR REPLACE FUNCTION public.compute_cleaner_weekly_settlement(p_cleaner_id uuid, p_week_start timestamp with time zone DEFAULT NULL::timestamp with time zone, p_persist boolean DEFAULT true)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_bounds        RECORD;
  v_anchor        TIMESTAMPTZ := COALESCE(p_week_start, now());
  v_total_jobs    INT := 0;
  v_total_earn    INT := 0;
  v_total_fee     INT := 0;
  v_earn_a_pagar  INT := 0;   -- ganho dos trabalhos que a Bora ainda deve
  v_fee_em_divida INT := 0;   -- taxa da Bora que ficou na mao do prestador
  v_comp          INT := 0;   -- 24/11/2026: deslocacoes pagas quando o cliente cancelou com ela a caminho
  v_te_earn       INT := 0;   -- 30/11/2026: tempo extra pago (parte da profissional)
  v_te_fee        INT := 0;   -- 30/11/2026: tempo extra pago (parte da Bora)
  v_te_a_pagar    INT := 0;   -- tempo extra pago com cartao/MB Way: a Bora deve-lhe
  v_te_divida     INT := 0;   -- tempo extra pago em dinheiro: ela deve a parte da Bora
  v_net           INT := 0;
  v_id            UUID;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT * INTO v_bounds
  FROM public.driver_settlement_week_bounds(v_anchor);

  SELECT
    COUNT(*),
    COALESCE(SUM(cleaner_earnings_cents), 0),
    COALESCE(SUM(bora_fee_cents), 0),
    COALESCE(SUM(cleaner_earnings_cents)
             FILTER (WHERE payment_method IS DISTINCT FROM 'cash'), 0),
    COALESCE(SUM(bora_fee_cents)
             FILTER (WHERE payment_method = 'cash'), 0)
  INTO v_total_jobs, v_total_earn, v_total_fee, v_earn_a_pagar, v_fee_em_divida
  FROM public.cleaning_bookings
  WHERE cleaner_id = p_cleaner_id
    AND status = 'completed'
    AND COALESCE(is_test_order, false) = false
    AND COALESCE(completed_at, scheduled_at) >= v_bounds.week_start
    AND COALESCE(completed_at, scheduled_at) <= v_bounds.week_end;

  SELECT COALESCE(SUM(cleaner_compensation_cents), 0) INTO v_comp
  FROM public.cleaning_bookings
  WHERE cleaner_id = p_cleaner_id
    AND status = 'cancelled_client'
    AND cleaner_compensation_cents > 0
    AND COALESCE(is_test_order, false) = false
    AND cancelled_at >= v_bounds.week_start
    AND cancelled_at <= v_bounds.week_end;

  -- 30/11/2026: tempo extra pago e aplicado, das limpezas concluidas nesta semana
  SELECT
    COALESCE(SUM(t.pro_cents), 0),
    COALESCE(SUM(t.cents - t.pro_cents), 0),
    COALESCE(SUM(t.pro_cents) FILTER (WHERE t.metodo <> 'cash'), 0),
    COALESCE(SUM(t.cents - t.pro_cents) FILTER (WHERE t.metodo = 'cash'), 0)
  INTO v_te_earn, v_te_fee, v_te_a_pagar, v_te_divida
  FROM public.cleaning_tempo_extra t
  JOIN public.cleaning_bookings b ON b.id = t.booking_id
  WHERE t.cleaner_id = p_cleaner_id
    AND t.estado = 'pago'
    AND t.aplicado_em IS NOT NULL
    AND b.status = 'completed'
    AND COALESCE(b.is_test_order, false) = false
    AND COALESCE(b.completed_at, b.scheduled_at) >= v_bounds.week_start
    AND COALESCE(b.completed_at, b.scheduled_at) <= v_bounds.week_end;

  v_total_earn    := v_total_earn + v_comp + v_te_earn;
  v_total_fee     := v_total_fee + v_te_fee;
  v_earn_a_pagar  := v_earn_a_pagar + v_comp + v_te_a_pagar;
  v_fee_em_divida := v_fee_em_divida + v_te_divida;

  -- Era `v_net := v_total_earn`. Pagava as limpezas de dinheiro outra vez.
  v_net := v_earn_a_pagar - v_fee_em_divida;

  IF p_persist THEN
    INSERT INTO public.cleaner_weekly_settlements (
      cleaner_id, week_start_at, week_end_at,
      total_jobs, total_earnings_cents, total_bora_fee_cents,
      net_payout_cents, direction, status
    ) VALUES (
      p_cleaner_id, v_bounds.week_start, v_bounds.week_end,
      v_total_jobs, v_total_earn, v_total_fee,
      v_net,
      CASE WHEN v_net < 0 THEN 'cleaner_to_bora' ELSE 'bora_to_cleaner' END,
      'pending'
    )
    ON CONFLICT (cleaner_id, week_start_at) DO UPDATE SET
      week_end_at          = EXCLUDED.week_end_at,
      total_jobs           = EXCLUDED.total_jobs,
      total_earnings_cents = EXCLUDED.total_earnings_cents,
      total_bora_fee_cents = EXCLUDED.total_bora_fee_cents,
      net_payout_cents     = EXCLUDED.net_payout_cents,
      direction            = EXCLUDED.direction
    RETURNING id INTO v_id;
  END IF;

  RETURN jsonb_build_object(
    'cleaner_id',            p_cleaner_id,
    'week_start',            v_bounds.week_start,
    'week_end',              v_bounds.week_end,
    'total_jobs',            v_total_jobs,
    'total_earnings_cents',  v_total_earn,
    'total_bora_fee_cents',  v_total_fee,
    'earnings_a_pagar_cents', v_earn_a_pagar,
    'fee_em_divida_cents',   v_fee_em_divida,
    'compensacoes_deslocacao_cents', v_comp,
    'tempo_extra_pro_cents', v_te_earn,
    'net_payout_cents',      v_net,
    'settlement_id',         v_id,
    'persisted',             p_persist
  );
END;
$function$;
