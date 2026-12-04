-- PARTE 3 — refazer o acerto da semana 23/11 da conta de trabalho do Danilo (4f61dd31).
-- Só DEPOIS das partes 1 e 2 (precisa da compute_driver_settlement nova, sem pedidos de teste).
-- Autorização do Danilo 04/12/2026 19:25 ("o pedido que foi teste também, pode apagar").
-- Nenhum pedido se apaga. A linha fica paga, com a mesma data e o mesmo método.
--
-- Contas (provadas por leitura a 04/12, fórmula do acerto copiada e conferida ao cêntimo):
--   antes : 9 entregas, ganhos 48,02, em mão 77,51, compras 51,90, ajuste 4,89 → líquido 22,41
--   depois: 8 entregas, ganhos 43,09, em mão 69,20, compras 49,90, ajuste 3,51 → líquido 23,79
--   (pedido de teste 4cc82475: ganho 4,93, em mão 8,31, compra 2,00 → pesava −1,38)
-- Gatilhos vistos: _acerto_pago_congelado só age paid→paid (por isso reabre-se primeiro);
-- _recibo_trava_pagamento não retém (conta_dono); _settlement_receipt_enqueue não manda novo
-- email (settlement_receipts_uniq + ON CONFLICT DO NOTHING; só acorda a Edge).

BEGIN;

CREATE TABLE IF NOT EXISTS public.bkp_driver_weekly_settlements_20261204 AS
  SELECT * FROM public.driver_weekly_settlements WHERE false;
INSERT INTO public.bkp_driver_weekly_settlements_20261204
  SELECT * FROM public.driver_weekly_settlements WHERE id = 'e7bb6b89-0e98-4abb-bfa5-0477902098f4';

-- 1) reabrir
UPDATE public.driver_weekly_settlements SET status = 'pending'
 WHERE id = 'e7bb6b89-0e98-4abb-bfa5-0477902098f4' AND status = 'paid';

-- 2) recalcular com a função nova (grava na mesma linha: ON CONFLICT driver_id, week_start_at)
SELECT public.compute_driver_settlement('4f61dd31-5e9e-4a7c-a557-7d53d2ceded7'::uuid,
                                        '2026-11-23T00:00:00+00'::timestamptz, true);

-- 3) voltar a pôr paga, mesma data, mesmo método, mesma pessoa
UPDATE public.driver_weekly_settlements
   SET status = 'paid',
       paid_at = '2026-11-30T17:54:50.04128+00',
       paid_by = 'c9fccf85-03ee-4efc-83bf-613f211a78ff',
       payment_method = 'mbway',
       notes = 'Pago por MB Way (Danilo avisou 30/11) · 04/12: pedido de teste 4cc82475 tirado por ordem do Danilo; diferença ficou na própria conta do dono'
 WHERE id = 'e7bb6b89-0e98-4abb-bfa5-0477902098f4';

-- 4) auditoria
INSERT INTO public.admin_audit_log (action, entity_type, entity_id, entity_id_text, details)
SELECT 'acerto_refeito_sem_pedido_teste', 'driver_weekly_settlements', s.id, s.id::text,
       jsonb_build_object(
         'autorizacao', 'Danilo 04/12/2026 19:25 (Claude.ai): o pedido que foi teste também, pode apagar',
         'missao', 'acerto-sem-teste-2026-12-04',
         'pedido_teste', '4cc82475-4e55-4a16-a9b6-b63d6f10a7a6',
         'antes', (SELECT to_jsonb(b) - 'notes' FROM public.bkp_driver_weekly_settlements_20261204 b WHERE b.id = s.id),
         'depois', to_jsonb(s) - 'notes',
         'nota', 'diferença (1,38 €) ficou na própria conta do dono; nenhum pedido apagado')
  FROM public.driver_weekly_settlements s
 WHERE s.id = 'e7bb6b89-0e98-4abb-bfa5-0477902098f4';

-- 5) conferir ANTES do commit: tem de dar 8 | 43.09 | 69.20 | 49.90 | 3.51 | 23.79 | paid | 2026-11-30 17:54:50
SELECT total_deliveries, total_earnings, total_cash_received, total_reimbursements,
       cash_adjustments_due, net_balance, status, paid_at, payment_method, notes
  FROM public.driver_weekly_settlements WHERE id = 'e7bb6b89-0e98-4abb-bfa5-0477902098f4';

COMMIT;  -- se o SELECT de cima não der 23.79 / paid, trocar por ROLLBACK
