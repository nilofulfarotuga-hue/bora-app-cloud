-- 30/11/2026 — missão cancelar-escolha-reserva-2026-11-30, bloco B2.
-- Autorização do Danilo: 30/11/2026 05:09 ("faz do jeito que a Uber faz") e "eu autorizo" às 05:33.
-- NÃO muda preços, comissões nem taxas.
--
-- RESERVAR NO CARTÃO E COBRAR DEPOIS (padrão Uber), só cartão, só pedidos de entrega.
-- O banco do cliente só RESERVA o valor ao pagar; a Bora cobra quando o pedido avança (o restaurante
-- parceiro aceita, ou o estafeta aceita). Cancelar antes disso liberta a reserva e não custa nada.
--
--   orders.payment_status = 'authorized'           reservado, por cobrar (para as apps conta como pago)
--   orders.payment_status = 'paid'                 cobrado — daqui em diante é tudo como antes
--   orders.payment_status = 'cancelled_no_charge'  a reserva foi libertada, nada foi cobrado
--
-- Esta migração só prepara o terreno. Quem fala com a Stripe é a Edge Function capturar-reserva-pedido
-- (supabase/functions/capturar-reserva-pedido) e o módulo _shared/reserva_cartao.ts.
-- O interruptor cartao_reserva_ligado NASCE DESLIGADO: aplicar isto não muda nada para ninguém.

-- ── 1. Interruptor e afinações (nenhum é preço) ─────────────────────────────────────────────────────
INSERT INTO public.platform_settings (key, value, description, category) VALUES
  ('cartao_reserva_ligado', 'false'::jsonb,
   'Cartão: reservar o valor ao pagar e cobrar só quando o pedido avança (o restaurante parceiro ou o estafeta aceita). Desligado = cobra logo, como sempre. Só ligar depois de publicadas as funções create-payment-intent v31, finalize-order-from-intent v18, capturar-reserva-pedido e os dois webhooks, e de a Stripe mandar o evento payment_intent.amount_capturable_updated.',
   'pagamentos'),
  ('cartao_reserva_servicos', '"restaurant,storeShopping"'::jsonb,
   'Cartão: tipos de pedido que reservam em vez de cobrar logo (separados por vírgula). Os outros cobram logo.',
   'pagamentos'),
  ('cartao_reserva_max_dias_marcado', '4'::jsonb,
   'Cartão: um pedido marcado para mais dias do que isto cobra logo, porque a reserva do cartão caduca (Visa: 4 dias e 18 horas num cartão guardado; os outros 7 dias).',
   'pagamentos'),
  ('cartao_reserva_margem_horas', '12'::jsonb,
   'Cartão: quando faltar menos do que estas horas para a reserva caducar e o pedido ainda estiver vivo, cobra-se sozinho para não perder o pagamento.',
   'pagamentos'),
  ('cartao_reserva_piloto', '""'::jsonb,
   'Cartão: ENSAIO da reserva. Com ids de utilizador aqui (separados por vírgula), só essas contas reservam; os outros clientes cobram logo. Vazio = vale para todos os clientes.',
   'pagamentos')
ON CONFLICT (key) DO NOTHING;

-- ── 2. O que se sabe da reserva de cada pedido ──────────────────────────────────────────────────────
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS reserva_cents        integer,
  ADD COLUMN IF NOT EXISTS reserva_expira_em    timestamptz,
  ADD COLUMN IF NOT EXISTS reserva_capturada_em timestamptz,
  ADD COLUMN IF NOT EXISTS reserva_libertada_em timestamptz,
  ADD COLUMN IF NOT EXISTS reserva_tentativas   integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS reserva_erro         text,
  ADD COLUMN IF NOT EXISTS reserva_alertada_em  timestamptz;
COMMENT ON COLUMN public.orders.reserva_cents IS 'Cartão: valor que ficou reservado ao pagar (cêntimos). NULL = pedido cobrado logo, sem reserva.';
COMMENT ON COLUMN public.orders.reserva_expira_em IS 'Cartão: até quando a Stripe segura a reserva (capture_before).';
COMMENT ON COLUMN public.orders.reserva_capturada_em IS 'Cartão: quando a reserva foi cobrada.';
COMMENT ON COLUMN public.orders.reserva_libertada_em IS 'Cartão: quando a reserva foi libertada sem cobrar (pedido cancelado antes de avançar) ou caiu.';
COMMENT ON COLUMN public.orders.reserva_tentativas IS 'Cartão: quantas vezes a cobrança da reserva falhou.';
COMMENT ON COLUMN public.orders.reserva_erro IS 'Cartão: último erro ao cobrar a reserva.';
COMMENT ON COLUMN public.orders.reserva_alertada_em IS 'Cartão: quando o admin foi avisado de que a cobrança está a falhar (um aviso por pedido).';

-- A ronda procura poucos pedidos: índice só sobre os que têm reserva por tratar.
CREATE INDEX IF NOT EXISTS orders_reserva_por_tratar_idx
  ON public.orders (created_at)
  WHERE payment_status = 'authorized'
     OR (reserva_cents > 0 AND reserva_capturada_em IS NULL AND reserva_libertada_em IS NULL);

-- ── 3. Chamar a função que cobra / liberta ──────────────────────────────────────────────────────────
-- Mesmo molde de fn_reembolso_cancelado_pelo_sistema: chave e endereço do cofre, pg_net (corre depois
-- do commit). Uma falha aqui nunca trava a mudança de estado do pedido: fica em e2e_log e a ronda de
-- 2 em 2 minutos apanha o pedido.
CREATE OR REPLACE FUNCTION public._reserva_cartao_chamar(p_acao text, p_order_id text)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'vault'
AS $f$
DECLARE
  v_url text;
  v_key text;
  v_req bigint;
BEGIN
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;
  IF v_key IS NULL THEN
    RAISE EXCEPTION 'segredo service_role_key em falta no cofre';
  END IF;
  SELECT net.http_post(
    url := COALESCE(v_url, 'https://ojykpzwqrtusfeakzrna.supabase.co') || '/functions/v1/capturar-reserva-pedido',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_key),
    body := CASE WHEN p_order_id IS NULL THEN jsonb_build_object('acao', p_acao)
                 ELSE jsonb_build_object('acao', p_acao, 'order_id', p_order_id) END,
    timeout_milliseconds := 55000
  ) INTO v_req;
  RETURN v_req;
END $f$;
REVOKE ALL ON FUNCTION public._reserva_cartao_chamar(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._reserva_cartao_chamar(text, text) TO service_role;

-- O pedido reservado mudou de estado: avançou → cobrar; morreu → libertar.
CREATE OR REPLACE FUNCTION public._orders_reserva_cartao_avanca()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
DECLARE
  v_acao text;
BEGIN
  IF NEW.status::text IN ('cancelled', 'rejected') THEN
    v_acao := 'libertar';
  ELSIF NEW.status::text IN ('driverAccepted', 'pickedUp', 'onTheWay', 'readyForPickup', 'delivered')
     -- restaurante parceiro: aceitou e começou a preparar
     OR (NEW.status::text = 'preparing' AND COALESCE(NEW.is_partner_store, false)
         AND NEW.service_type::text IN ('restaurant', 'takeaway')) THEN
    v_acao := 'capturar';
  ELSE
    RETURN NEW;
  END IF;
  BEGIN
    PERFORM public._reserva_cartao_chamar(v_acao, NEW.id::text);
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING '_orders_reserva_cartao_avanca: pedido % (%) — %', NEW.id, v_acao, SQLERRM;
    BEGIN
      INSERT INTO public.e2e_log (fluxo, passo, estado, detalhe)
      VALUES ('reserva_cartao', NEW.id::text, 'erro', left(format('gatilho %s: %s', v_acao, SQLERRM), 500));
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END;
  RETURN NEW;
END $f$;
REVOKE ALL ON FUNCTION public._orders_reserva_cartao_avanca() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_zz_reserva_cartao_avanca ON public.orders;
CREATE TRIGGER trg_zz_reserva_cartao_avanca
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status IS DISTINCT FROM OLD.status
        AND (NEW.payment_status = 'authorized'
             OR (NEW.reserva_cents > 0 AND NEW.reserva_capturada_em IS NULL AND NEW.reserva_libertada_em IS NULL)))
  EXECUTE FUNCTION public._orders_reserva_cartao_avanca();

-- ── 4. Ronda de segurança, de 2 em 2 minutos ────────────────────────────────────────────────────────
-- Só chama a função quando há alguma reserva por tratar (não gasta uma chamada à toa de 2 em 2 min).
CREATE OR REPLACE FUNCTION public._cron_reserva_cartao_varrer()
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $f$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.orders
     WHERE created_at > now() - interval '10 days'
       AND (payment_status = 'authorized'
            OR (reserva_cents > 0 AND reserva_capturada_em IS NULL AND reserva_libertada_em IS NULL))
  ) THEN
    RETURN NULL;
  END IF;
  RETURN public._reserva_cartao_chamar('varrer', NULL);
EXCEPTION WHEN OTHERS THEN
  RAISE WARNING '_cron_reserva_cartao_varrer: %', SQLERRM;
  BEGIN
    INSERT INTO public.e2e_log (fluxo, passo, estado, detalhe)
    VALUES ('reserva_cartao', 'ronda', 'erro', left(SQLERRM, 500));
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  RETURN NULL;
END $f$;
REVOKE ALL ON FUNCTION public._cron_reserva_cartao_varrer() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public._cron_reserva_cartao_varrer() TO service_role;

SELECT cron.schedule('reserva-cartao-varrer', '*/2 * * * *', 'select public._cron_reserva_cartao_varrer()');
