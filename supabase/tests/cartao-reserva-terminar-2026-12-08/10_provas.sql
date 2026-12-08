-- Provas da missão cartao-reserva-terminar-2026-12-08 (Postgres LOCAL). Cada prova rebenta se falhar.
-- _reserva_cartao_chamar (que no ar chama a Edge capturar-reserva-pedido) é trocada por uma que só
-- anota a chamada: assim vê-se o que o gatilho trg_zz_reserva_cartao_avanca pede, sem Stripe nenhuma.
CREATE TABLE IF NOT EXISTS public.chamadas (acao text, order_id text);
TRUNCATE public.chamadas;
CREATE OR REPLACE FUNCTION public._reserva_cartao_chamar(p_acao text, p_order_id text) RETURNS bigint
LANGUAGE sql AS $$ INSERT INTO public.chamadas VALUES (p_acao, p_order_id); SELECT 1::bigint $$;

TRUNCATE public.orders;
INSERT INTO public.orders (id, status, payment_method, payment_status, payment_intent_id, is_partner_store, service_type, created_at, reserva_cents) VALUES
  ('mercado-res',  'created', 'card', 'authorized', 'pi_1', false, 'storeShopping', now(), 2500),
  ('mercado-pend', 'created', 'card', 'pending',    'pi_2', false, 'storeShopping', now(), NULL),
  ('parc-30min',   'created', 'card', 'authorized', 'pi_3', true,  'restaurant',    now() - interval '31 minutes', 1800),
  ('parc-10min',   'created', 'card', 'authorized', 'pi_4', true,  'restaurant',    now() - interval '10 minutes', 1800),
  ('parc-aceita',  'created', 'card', 'authorized', 'pi_5', true,  'restaurant',    now(), 1500),
  ('cancela',      'created', 'card', 'authorized', 'pi_6', false, 'storeShopping', now(), 1200),
  ('pago-normal',  'created', 'card', 'paid',       'pi_7', false, 'storeShopping', now(), NULL),
  ('dinheiro',     'created', 'cash', 'pending',    NULL,   true,  'restaurant',    now(), NULL);

DO $t$
DECLARE n int; s text; rebentou boolean;
BEGIN
  -- P1. Não-parceiro reservado: o finalize passa-o a callingDriver (antes da migração: PAYMENT_NOT_CONFIRMED).
  UPDATE public.orders SET status = 'callingDriver' WHERE id = 'mercado-res';
  SELECT status INTO s FROM public.orders WHERE id = 'mercado-res';
  IF s <> 'callingDriver' THEN RAISE EXCEPTION 'P1 falhou: %', s; END IF;
  IF EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'mercado-res') THEN
    RAISE EXCEPTION 'P1 falhou: chamar o estafeta não pode cobrar';
  END IF;
  RAISE NOTICE 'P1 ok: pedido reservado de mercado sai de created para callingDriver, sem cobrar';

  -- P2. Cartão NÃO confirmado continua barrado (a guarda de sempre mantém-se).
  rebentou := false;
  BEGIN UPDATE public.orders SET status = 'callingDriver' WHERE id = 'mercado-pend';
  EXCEPTION WHEN OTHERS THEN rebentou := SQLERRM LIKE 'PAYMENT_NOT_CONFIRMED%'; END;
  IF NOT rebentou THEN RAISE EXCEPTION 'P2 falhou: pagamento pendente passou o portão'; END IF;
  RAISE NOTICE 'P2 ok: cartão pendente continua sem poder avançar';

  -- P3. O estafeta aceita o mercado reservado → cobra.
  UPDATE public.orders SET status = 'driverAccepted' WHERE id = 'mercado-res';
  IF NOT EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'mercado-res' AND acao = 'capturar') THEN
    RAISE EXCEPTION 'P3 falhou: estafeta aceitou e não se cobrou';
  END IF;
  RAISE NOTICE 'P3 ok: estafeta aceita (loja não-parceira) → capturar';

  -- P4. A loja parceira aceita (created → preparing) → cobra (antes da migração: PAYMENT_NOT_CONFIRMED).
  UPDATE public.orders SET status = 'preparing' WHERE id = 'parc-aceita';
  IF NOT EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'parc-aceita' AND acao = 'capturar') THEN
    RAISE EXCEPTION 'P4 falhou: parceiro aceitou e não se cobrou';
  END IF;
  RAISE NOTICE 'P4 ok: restaurante parceiro aceita → capturar';

  -- P5. Regra dos 30 minutos: o Bora aceita pela loja que não respondeu → preparing → cobra.
  --     O pedido com 10 minutos fica à espera do parceiro.
  n := public.partner_sem_resposta_chamar_estafeta();
  IF n <> 1 THEN RAISE EXCEPTION 'P5 falhou: aceitou % pedidos (esperado 1)', n; END IF;
  SELECT status INTO s FROM public.orders WHERE id = 'parc-30min';
  IF s <> 'preparing' THEN RAISE EXCEPTION 'P5 falhou: parc-30min ficou %', s; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'parc-30min' AND acao = 'capturar') THEN
    RAISE EXCEPTION 'P5 falhou: o Bora aceitou e não se cobrou';
  END IF;
  SELECT status INTO s FROM public.orders WHERE id = 'parc-10min';
  IF s <> 'created' THEN RAISE EXCEPTION 'P5 falhou: parc-10min ficou %', s; END IF;
  IF EXISTS (SELECT 1 FROM public.order_lifecycle_errors) THEN RAISE EXCEPTION 'P5 falhou: erro registado'; END IF;
  RAISE NOTICE 'P5 ok: aos 30 min o Bora aceita pelo parceiro → capturar; aos 10 min espera';

  -- P6. Cancelado antes de cobrar → libertar (sem cobrar).
  UPDATE public.orders SET status = 'cancelled' WHERE id = 'cancela';
  IF NOT EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'cancela' AND acao = 'libertar')
     OR EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'cancela' AND acao = 'capturar') THEN
    RAISE EXCEPTION 'P6 falhou';
  END IF;
  RAISE NOTICE 'P6 ok: cancelado antes de cobrar → libertar';

  -- P7. Pedido pago à cabeça (interruptor desligado, como hoje): nada muda, o gatilho da reserva não mexe.
  UPDATE public.orders SET status = 'callingDriver' WHERE id = 'pago-normal';
  UPDATE public.orders SET status = 'driverAccepted' WHERE id = 'pago-normal';
  UPDATE public.orders SET status = 'cancelled' WHERE id = 'pago-normal';
  IF EXISTS (SELECT 1 FROM public.chamadas WHERE order_id = 'pago-normal') THEN RAISE EXCEPTION 'P7 falhou'; END IF;
  RAISE NOTICE 'P7 ok: pedido pago normal não chama a reserva';

  -- P8. Dinheiro continua a passar.
  UPDATE public.orders SET status = 'preparing' WHERE id = 'dinheiro';
  RAISE NOTICE 'P8 ok: dinheiro passa';

  -- P9. Os três portões do parceiro aceitam o reservado e continuam a barrar o pendente.
  UPDATE public.orders SET status = 'readyForPickup', payment_status = 'authorized' WHERE id = 'parc-10min';
  IF public.partner_mark_ready('parc-10min') <> 'ok' OR public.admin_loja_marcar_pronto('parc-10min') <> 'ok'
     OR public.partner_auto_dispatch_ready_orders() < 1 THEN RAISE EXCEPTION 'P9 falhou (reservado)'; END IF;
  IF public.partner_mark_ready('mercado-pend') <> 'payment_not_confirmed'
     OR public.admin_loja_marcar_pronto('mercado-pend') <> 'payment_not_confirmed' THEN
    RAISE EXCEPTION 'P9 falhou (pendente passou)';
  END IF;
  RAISE NOTICE 'P9 ok: marcar pronto / despacho do parceiro aceitam reservado, barram pendente';
END $t$;
SELECT 'TODAS AS PROVAS PASSARAM' AS resultado;
