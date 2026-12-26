-- 22/12/2026, autorizado pelo Danilo no chat (08:45): net_payout_cents de limpeza e lavagem ja vem
-- com a taxa Bora em dinheiro descontada (compute_cleaner/washer_weekly_settlement: v_earn_a_pagar - v_fee_em_divida).
-- A vista marcava divida_ja_abatida=false e descontava outra vez (a taxa saia a dobrar). So muda essa marca.
CREATE OR REPLACE VIEW public.v_acerto_semanal_unificado AS
WITH por_papel AS (
  SELECT s.driver_id AS user_id,
    date_trunc('week'::text, (s.week_start_at AT TIME ZONE 'Europe/Lisbon'::text))::date AS semana,
    'driver'::text AS papel,
    s.total_deliveries AS trabalhos,
    round(s.net_balance * 100::numeric)::bigint AS liquido_cents,
    round(COALESCE(s.cash_adjustments_due, 0::numeric) * 100::numeric)::bigint AS divida_cents,
    true AS divida_ja_abatida,
    s.status AS estado
  FROM driver_weekly_settlements s
  UNION ALL
  SELECT c.user_id,
    date_trunc('week'::text, (s.week_start_at AT TIME ZONE 'Europe/Lisbon'::text))::date,
    'cleaner'::text,
    s.total_jobs,
    s.net_payout_cents::bigint,
    COALESCE(( SELECT sum(b.bora_fee_cents)
      FROM cleaning_bookings b
      WHERE b.cleaner_id = s.cleaner_id AND b.payment_method = 'cash'::text AND b.payment_status = 'cash_pending'::text AND COALESCE(b.completed_at, b.scheduled_at) >= s.week_start_at AND COALESCE(b.completed_at, b.scheduled_at) <= s.week_end_at), 0::bigint),
    true,
    s.status
  FROM cleaner_weekly_settlements s
    JOIN cleaners c ON c.id = s.cleaner_id
  UNION ALL
  SELECT w.user_id,
    date_trunc('week'::text, (s.week_start_at AT TIME ZONE 'Europe/Lisbon'::text))::date,
    'washer'::text,
    s.total_jobs,
    s.net_payout_cents::bigint,
    COALESCE(( SELECT sum(b.bora_fee_cents)
      FROM carwash_bookings b
      WHERE b.washer_id = s.washer_id AND b.payment_method = 'cash'::text AND b.payment_status = 'cash_pending'::text AND COALESCE(b.completed_at, b.scheduled_at) >= s.week_start_at AND COALESCE(b.completed_at, b.scheduled_at) <= s.week_end_at), 0::bigint),
    true,
    s.status
  FROM washer_weekly_settlements s
    JOIN washers w ON w.id = s.washer_id
)
SELECT p.user_id,
  p.semana,
  u.email,
  jsonb_object_agg(p.papel, jsonb_build_object('trabalhos', p.trabalhos, 'liquido_cents', p.liquido_cents, 'divida_cents', p.divida_cents, 'divida_ja_abatida', p.divida_ja_abatida, 'estado', p.estado)) AS detalhe,
  sum(p.trabalhos) AS trabalhos_total,
  sum(GREATEST(p.liquido_cents, 0::bigint)) AS a_receber_cents,
  sum(p.divida_cents) AS divida_cents,
  COALESCE(sum(p.divida_cents) FILTER (WHERE NOT p.divida_ja_abatida), 0::numeric) AS divida_por_abater_cents,
  sum(p.liquido_cents) - COALESCE(sum(p.divida_cents) FILTER (WHERE NOT p.divida_ja_abatida), 0::numeric) AS total_cents,
  CASE
    WHEN (sum(p.liquido_cents) - COALESCE(sum(p.divida_cents) FILTER (WHERE NOT p.divida_ja_abatida), 0::numeric)) > 0::numeric THEN 'bora_paga'::text
    WHEN (sum(p.liquido_cents) - COALESCE(sum(p.divida_cents) FILTER (WHERE NOT p.divida_ja_abatida), 0::numeric)) < 0::numeric THEN 'pessoa_deve'::text
    ELSE 'zero'::text
  END AS sentido,
  bool_and(p.estado = ANY (ARRAY['paid'::text, 'received'::text])) AS tudo_pago
FROM por_papel p
  LEFT JOIN auth.users u ON u.id = p.user_id
GROUP BY p.user_id, p.semana, u.email;
