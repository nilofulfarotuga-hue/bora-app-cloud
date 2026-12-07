-- PROPOSTA (NÃO APLICADA) · 07/12/2026 · missão fecho-tudo-2026-12-07 · achado do BLOCO D1.
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (crédito na carteira do estafeta).
--
-- ERRO: admin_mark_receipt_paid (botão "pagar na carteira") e admin_mark_receipt_paid_external
-- (MB WAY / dinheiro / transferência) pagam SEMPRE driver_typed_total_cents (o talão inteiro) e
-- ainda gravam esse valor por cima de reimbursement_amount_cents. Num pedido A DINHEIRO com
-- prémio do check-in o finalizar grava reimbursement_amount_cents = só o custo do prémio (o resto o
-- estafeta já recebeu do cliente em mão). Resultado: o botão pagaria o talão inteiro.
-- Exemplo (simulado, recibo 1c175b3e do pedido e76752b0): talão 25,50 €, prémio 8,61 €.
-- Hoje: crédito 25,50 €. Certo: 8,61 €. Pagaria 16,89 € a mais.
-- Em MB WAY/cartão os dois campos são iguais (prova: todos os pending_admin reais a 07/12 têm
-- reimbursement_amount_cents = driver_typed_total_cents), por isso nada muda nesses pedidos.
-- admin_corrigir_talao já grava os dois campos iguais: continua certo.
--
-- CONSERTO: v_valor := COALESCE(reimbursement_amount_cents, driver_typed_total_cents), a mesma
-- conta de order_driver_reimbursement, admin_pendencias_operacao, extrato_prestador e
-- admin_extrato_dono (estes dois corrigidos em 20261207213018). Resto do corpo igual.
-- Antes (md5 pg_get_functiondef): admin_mark_receipt_paid c149f3a976a393b327c95a94f2b06a25,
-- admin_mark_receipt_paid_external 13a2fd12b41d10626b15bc734a57f4cc.

CREATE OR REPLACE FUNCTION public.admin_mark_receipt_paid(p_receipt_id uuid, p_admin_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_receipt RECORD;
  v_order   RECORD;
  v_admin   uuid := auth.uid();
  v_valor   integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'NOT_ADMIN';
  END IF;
  SELECT * INTO v_receipt FROM public.order_receipts_v2 WHERE id = p_receipt_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RECEIPT_NOT_FOUND'; END IF;
  IF v_receipt.reimbursement_status <> 'pending_admin' THEN
    RAISE EXCEPTION 'INVALID_STATUS: %', v_receipt.reimbursement_status;
  END IF;
  SELECT user_id, assigned_driver_id INTO v_order FROM public.orders WHERE id = v_receipt.order_id;
  IF v_order.assigned_driver_id IS NULL THEN
    RAISE EXCEPTION 'ORDER_WITHOUT_DRIVER: o pedido % não tem estafeta — não há carteira para creditar', v_receipt.order_id;
  END IF;
  -- 07/12/2026: o valor a pagar é o do reembolso (em dinheiro com prémio = só o custo do prémio).
  v_valor := COALESCE(v_receipt.reimbursement_amount_cents, v_receipt.driver_typed_total_cents);

  UPDATE public.order_receipts_v2
     SET reimbursement_status       = 'admin_paid',
         reimbursement_amount_cents = v_valor,
         reimbursement_processed_at = now(),
         reimbursement_admin_id     = v_admin,
         reimbursement_admin_notes  = p_admin_notes,
         reimbursement_method       = 'wallet'
   WHERE id = p_receipt_id;

  INSERT INTO public.wallet_transactions (
    user_id, amount_cents, kind, reason, related_order_id, related_admin_id, idempotency_key
  ) VALUES (
    v_order.assigned_driver_id::uuid,
    v_valor,
    'reimbursement_storeshopping',
    'Reembolso do talão creditado na carteira',
    v_receipt.order_id,
    v_admin,
    'reimb_paid_' || p_receipt_id::text
  )
  ON CONFLICT (idempotency_key) DO NOTHING;

  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (
    v_admin, 'receipt_paid', 'order_receipts_v2', p_receipt_id::text,
    jsonb_build_object(
      'order_id', v_receipt.order_id,
      'amount_cents', v_valor,
      'method', 'wallet',
      'notes', p_admin_notes
    )
  );
  RETURN jsonb_build_object(
    'success', true,
    'receipt_id', p_receipt_id,
    'method', 'wallet',
    'driver_credited_cents', v_valor
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_mark_receipt_paid_external(p_receipt_id uuid, p_method text, p_paid_at timestamp with time zone DEFAULT now(), p_reference text DEFAULT NULL::text, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_receipt RECORD;
  v_order   RECORD;
  v_admin   uuid := auth.uid();
  v_method  text := lower(trim(coalesce(p_method, '')));
  v_valor   integer;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'NOT_ADMIN';
  END IF;
  IF v_method NOT IN ('mbway', 'cash', 'transfer') THEN
    RAISE EXCEPTION 'METHOD_INVALID: % (esperado mbway | cash | transfer)', p_method;
  END IF;
  IF p_paid_at IS NULL OR p_paid_at > now() + interval '1 day' THEN
    RAISE EXCEPTION 'PAID_AT_INVALID';
  END IF;

  SELECT * INTO v_receipt FROM public.order_receipts_v2 WHERE id = p_receipt_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'RECEIPT_NOT_FOUND'; END IF;
  IF v_receipt.reimbursement_status <> 'pending_admin' THEN
    RAISE EXCEPTION 'INVALID_STATUS: %', v_receipt.reimbursement_status;
  END IF;
  SELECT user_id, assigned_driver_id INTO v_order FROM public.orders WHERE id = v_receipt.order_id;
  -- 07/12/2026: o valor a pagar é o do reembolso (em dinheiro com prémio = só o custo do prémio).
  v_valor := COALESCE(v_receipt.reimbursement_amount_cents, v_receipt.driver_typed_total_cents);

  UPDATE public.order_receipts_v2
     SET reimbursement_status         = 'admin_paid',
         reimbursement_amount_cents   = v_valor,
         reimbursement_processed_at   = now(),
         reimbursement_admin_id       = v_admin,
         reimbursement_admin_notes    = p_notes,
         reimbursement_method         = v_method,
         reimbursement_external_paid_at = p_paid_at,
         reimbursement_external_reference = NULLIF(trim(coalesce(p_reference, '')), '')
   WHERE id = p_receipt_id;

  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (
    v_admin, 'receipt_paid_external', 'order_receipts_v2', p_receipt_id::text,
    jsonb_build_object(
      'order_id', v_receipt.order_id,
      'driver_user_id', v_order.assigned_driver_id,
      'amount_cents', v_valor,
      'method', v_method,
      'paid_at', p_paid_at,
      'reference', p_reference,
      'notes', p_notes
    )
  );
  RETURN jsonb_build_object(
    'success', true,
    'receipt_id', p_receipt_id,
    'method', v_method,
    'paid_at', p_paid_at,
    'amount_cents', v_valor,
    'wallet_credited', false
  );
END;
$function$;
