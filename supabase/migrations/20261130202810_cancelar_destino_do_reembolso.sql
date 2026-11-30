-- 30/11/2026 — missão cancelar-escolha-reserva-2026-11-30, bloco B1.
-- Autorização do Danilo: 30/11/2026 05:09 ("faz do jeito que a Uber faz, os grandes fazem, já arruma
-- isso aí") e "eu autorizo" às 05:33, na Claude.ai. NÃO muda preços, comissões nem taxas.
--
-- Caso de origem: a cliente Isabel Rebelo (pedido def452f4) pediu ao suporte para cancelar; ninguém lhe
-- perguntou para onde queria o dinheiro, o aviso dizia "Reembolso em curso se aplicável" e a aprovação
-- ficou mais de uma hora parada.
--
-- O que esta migração faz:
--   1. orders.refund_destino — o destino que o cliente (ou o admin) escolheu: 'carteira' (saldo Bora) ou
--      'meio' (cartão / MB Way). É uma etiqueta: o dinheiro continua a ser movido pelas Edge Functions.
--   2. O aviso ao cliente no cancelamento (_notify_on_order_cancel) diz o destino certo.
--   3. Alerta ao Danilo (painel + Telegram, pelo notify_admin_urgent_push) quando um cancelamento pedido
--      ao suporte fica mais de 10 minutos por aprovar. Os minutos são um setting.
-- Nada aqui move dinheiro nem mexe em carteiras, tokens ou ledger.

-- ── 1. O destino escolhido ──────────────────────────────────────────────────────────────────────────
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS refund_destino text;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_refund_destino_chk') THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_refund_destino_chk CHECK (refund_destino IS NULL OR refund_destino IN ('carteira', 'meio'));
  END IF;
END $$;
COMMENT ON COLUMN public.orders.refund_destino IS
  'Cancelamento: para onde o cliente (ou o admin) escolheu que o dinheiro voltasse. carteira = saldo Bora, já; meio = cartão ou MB Way. NULL = sem escolha (vale o meio original, regra de 10/10/2026).';

-- ── 2. O texto do aviso ─────────────────────────────────────────────────────────────────────────────
-- Função pura (só texto), para se poder provar com SELECT. PT-PT, tratamento por tu, como a app.
CREATE OR REPLACE FUNCTION public._texto_destino_reembolso(
  p_payment_method text,
  p_payment_status text,
  p_refund_destino text,
  p_cancel_fee     numeric,
  p_total          numeric,
  p_saldo_cents    integer,
  p_iniciador      text DEFAULT NULL
) RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path TO 'public'
AS $f$
  SELECT CASE
    -- o cartão só tinha o valor reservado: nada foi cobrado
    WHEN COALESCE(p_payment_status, '') = 'authorized' THEN
      'O valor estava só reservado no teu cartão: a reserva foi libertada e não pagaste nada.'
      || CASE WHEN COALESCE(p_saldo_cents, 0) > 0 THEN ' O saldo Bora que usaste volta ao teu saldo.' ELSE '' END
    -- dinheiro, ou pagamento que não chegou a entrar
    WHEN COALESCE(p_payment_method, 'cash') NOT IN ('card', 'mbway')
      OR COALESCE(p_payment_status, '') NOT IN ('paid', 'partial_refund', 'refunded', 'refundPending', 'refund_pending') THEN
      CASE WHEN COALESCE(p_saldo_cents, 0) > 0 THEN 'O saldo Bora que usaste volta ao teu saldo.'
           ELSE 'Não te foi cobrado nada.' END
    -- a taxa de cancelamento come o valor todo (pedido já recolhido)
    WHEN COALESCE(p_total, 0) > 0 AND COALESCE(p_cancel_fee, 0) >= p_total THEN
      'Nesta fase do pedido já não há reembolso.'
    WHEN p_refund_destino = 'carteira' THEN
      'O reembolso fica no teu saldo Bora, já disponível.'
    -- cancelado pelo cliente e a função de cancelamento ainda não gravou a escolha (versão antiga no ar):
    -- não se afirma um destino que pode estar errado
    WHEN p_refund_destino IS NULL AND COALESCE(p_iniciador, 'client') = 'client' THEN
      'O reembolso segue para o destino que escolheste ao cancelar.'
    WHEN p_payment_method = 'mbway' THEN
      'O reembolso volta ao teu MB Way, normalmente na hora.'
      || CASE WHEN COALESCE(p_saldo_cents, 0) > 0 THEN ' A parte paga com saldo volta ao teu saldo Bora.' ELSE '' END
    ELSE
      'O reembolso volta ao teu cartão em 5 a 10 dias úteis.'
      || CASE WHEN COALESCE(p_saldo_cents, 0) > 0 THEN ' A parte paga com saldo volta ao teu saldo Bora.' ELSE '' END
  END
$f$;
REVOKE ALL ON FUNCTION public._texto_destino_reembolso(text, text, text, numeric, numeric, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._texto_destino_reembolso(text, text, text, numeric, numeric, integer, text) TO service_role;

-- Igual à versão no ar (20261027180000: guarda da demonstração, mesmo search_path, sem SECURITY DEFINER);
-- só muda a frase "Reembolso em curso se aplicável", que passa a dizer o destino.
CREATE OR REPLACE FUNCTION public._notify_on_order_cancel()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_destino text;
BEGIN
  -- modo_demo_loja (27/10): o fim de uma demonstracao ("Demonstracao concluida/terminada", sem custo)
  -- nao e um cancelamento para o cliente de demonstracao; nao se manda o aviso "Pedido cancelado".
  IF COALESCE(NEW.is_test_order, false) AND COALESCE(NEW.cancel_reason, '') LIKE 'Demonstracao%' THEN
    RETURN NEW;
  END IF;
  IF NEW.status = 'cancelled' AND OLD.status <> 'cancelled' AND NEW.user_id IS NOT NULL THEN
    -- 30/11/2026: diz para onde vai o dinheiro. Se o texto falhar por alguma razão, o aviso sai na mesma.
    BEGIN
      v_destino := public._texto_destino_reembolso(
        NEW.payment_method::text, NEW.payment_status::text, NEW.refund_destino,
        NEW.cancel_fee::numeric,
        COALESCE(NEW.customer_total, NEW.final_total, NEW.total)::numeric,
        COALESCE(NEW.wallet_applied_cents, 0),
        NEW.cancellation_initiator::text);
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '_notify_on_order_cancel: texto do destino falhou no pedido % — %', NEW.id, SQLERRM;
      v_destino := NULL;
    END;
    PERFORM _push_in_app_notification(
      NEW.user_id, 'cancellation',
      'Pedido cancelado',
      'O teu pedido ' || LEFT(NEW.id, 8) || ' foi cancelado.' || COALESCE(' ' || v_destino, ''),
      NEW.id
    );
  END IF;
  RETURN NEW;
END $function$;

-- ── 3. Alerta: cancelamento pedido ao suporte parado por aprovar ────────────────────────────────────
ALTER TABLE public.support_pending_actions ADD COLUMN IF NOT EXISTS alerta_atraso_em timestamptz;
COMMENT ON COLUMN public.support_pending_actions.alerta_atraso_em IS
  'Quando o admin foi avisado de que esta proposta está há demasiado tempo por aprovar (um aviso por proposta).';

INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('suporte_cancelamento_alerta_minutos', '10'::jsonb,
        'Suporte: minutos que um cancelamento pedido pelo cliente ao robô pode ficar por aprovar antes de o admin ser avisado (painel e Telegram). 0 = sem aviso.',
        'suporte')
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public._cron_alerta_cancelamento_por_aprovar()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
DECLARE
  v_min    integer := 10;
  v_n      integer := 0;
  r        record;
  v_pedido text;
  v_espera integer;
  v_dest   text;
BEGIN
  BEGIN
    SELECT COALESCE(NULLIF(value #>> '{}', '')::integer, 10) INTO v_min
      FROM public.platform_settings WHERE key = 'suporte_cancelamento_alerta_minutos';
  EXCEPTION WHEN OTHERS THEN v_min := 10;
  END;
  v_min := COALESCE(v_min, 10);
  IF v_min <= 0 THEN RETURN 0; END IF;

  FOR r IN
    SELECT a.id, a.action_type, a.action_payload, a.proposed_at
      FROM public.support_pending_actions a
     WHERE a.status = 'pending'
       AND a.action_type IN ('CANCEL_PRE_PURCHASE', 'CANCEL_DURING_PURCHASE', 'RESERVATION_CANCEL')
       AND a.alerta_atraso_em IS NULL
       AND a.proposed_at < now() - make_interval(mins => v_min)
     ORDER BY a.proposed_at
     LIMIT 20
     FOR UPDATE SKIP LOCKED
  LOOP
    UPDATE public.support_pending_actions SET alerta_atraso_em = now() WHERE id = r.id;
    v_pedido := COALESCE(r.action_payload->>'order_id', r.action_payload->>'reservation_id', '');
    v_espera := GREATEST(v_min, floor(extract(epoch FROM now() - r.proposed_at) / 60)::integer);
    v_dest := CASE r.action_payload->>'refund_destination'
                WHEN 'carteira' THEN ' O cliente quer o dinheiro no saldo Bora.'
                WHEN 'meio' THEN ' O cliente quer o dinheiro de volta ao cartão ou MB Way.'
                ELSE '' END;
    BEGIN
      PERFORM public.notify_admin_urgent_push(
        'suporte_cancelamento_por_aprovar',
        format('Cancelamento à espera de aprovação há %s min · %s #%s. O cliente pediu ao suporte e ainda ninguém aprovou.%s',
               v_espera,
               CASE WHEN r.action_type = 'RESERVATION_CANCEL' THEN 'reserva' ELSE 'pedido' END,
               left(v_pedido, 8), v_dest),
        'support_pending_action', r.id::text,
        jsonb_build_object('action_type', r.action_type, 'order_id', NULLIF(v_pedido, ''), 'minutos', v_espera),
        '/admin/pending-actions');
    EXCEPTION WHEN OTHERS THEN
      -- o aviso falhou: desfaz a marca para a próxima volta tentar outra vez, e fica registado
      UPDATE public.support_pending_actions SET alerta_atraso_em = NULL WHERE id = r.id;
      RAISE WARNING '_cron_alerta_cancelamento_por_aprovar: aviso falhou (%): %', r.id, SQLERRM;
      BEGIN
        INSERT INTO public.e2e_log (fluxo, passo, estado, detalhe)
        VALUES ('cancelar-escolha-reserva-2026-11-30', 'alerta_por_aprovar', 'erro', left(format('%s: %s', r.id, SQLERRM), 500));
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
      CONTINUE;
    END;
    v_n := v_n + 1;
  END LOOP;
  RETURN v_n;
END $f$;
REVOKE ALL ON FUNCTION public._cron_alerta_cancelamento_por_aprovar() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._cron_alerta_cancelamento_por_aprovar() TO service_role;

SELECT cron.schedule('suporte-cancelamento-por-aprovar', '*/2 * * * *',
                     'select public._cron_alerta_cancelamento_por_aprovar()');
