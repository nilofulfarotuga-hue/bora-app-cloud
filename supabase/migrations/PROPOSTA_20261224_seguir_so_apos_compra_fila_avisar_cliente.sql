-- PROPOSTA (não aplicada pelo Claude Code no PC) — 24/12/2026, missão seguir-so-apos-compra
--
-- Porquê é proposta: fn_fila_avisar_cliente lê o cofre (vault.decrypted_secrets) e a trava do
-- modo automático recusa republicar funções que leem o cofre. Fica para a Claude.ai aplicar
-- (apply_migration) e depois mover este ficheiro para um nome sem PROPOSTA_.
--
-- O que muda: a trigger que avisa o cliente "O seu pedido já tem estafeta / está noutro pedido
-- perto de si" (push + notificação in-app 'order_queue') deixa de disparar em loja NÃO parceira
-- com a compra do estafeta por fazer (regra do Danilo 24/12/2026: o cliente só sabe do estafeta
-- depois de is_purchase_finalized). O push já está fechado na Edge notify-client v23 (qualquer
-- 'driverAccepted' escondido é ignorado, mesmo com título/corpo); falta a notificação in-app
-- (_push_in_app_notification) e a linha em fila_avisos_cliente, que só esta função escreve.
-- Única alteração: a guarda marcada com "-- 24/12/2026" logo depois da guarda do Favor.
-- Decisão de produto em aberto (não tomada aqui): se, depois da compra, o estafeta ainda tiver
-- outro pedido à frente, este aviso de fila perde-se de todo nesses pedidos (a trigger só corre
-- na mudança para driverAccepted). Para o recuperar seria preciso avaliar também quando
-- is_purchase_finalized passa a true — a decidir pela Claude.ai/Danilo.

CREATE OR REPLACE FUNCTION public.fn_fila_avisar_cliente()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid    uuid;
  v_f      record;
  v_rows   integer;
  v_key    text;
  v_url    text;
  v_titulo constant text := 'O seu pedido já tem estafeta';
  v_corpo  constant text := 'O estafeta está noutro pedido perto de si. '
                            'Assim que o terminar, segue para o seu.';
BEGIN
  IF NEW.status IS DISTINCT FROM 'driverAccepted'
     OR OLD.status IS NOT DISTINCT FROM NEW.status THEN
    RETURN NEW;
  END IF;
  -- Favor: o cliente escolheu a janela (até 3 h) — não se avisa.
  IF NEW.service_type = 'errand' OR NEW.user_id IS NULL OR NEW.assigned_driver_id IS NULL THEN
    RETURN NEW;
  END IF;
  -- 24/12/2026: loja não parceira com a compra do estafeta por fazer — o cliente ainda não sabe
  -- do estafeta (regra do Danilo; espelho de OrderModel.clientCanSeeDriver).
  IF NOT public.cliente_ve_estafeta(NEW.is_partner_store, NEW.service_type, NEW.is_purchase_finalized) THEN
    RETURN NEW;
  END IF;
  -- Um aviso nunca pode travar a aceitação do pedido.
  BEGIN
    SELECT d.user_id INTO v_uid FROM public.drivers d
     WHERE d.user_id::text = NEW.assigned_driver_id OR d.id::text = NEW.assigned_driver_id
     LIMIT 1;
    IF v_uid IS NULL THEN RETURN NEW; END IF;
    SELECT f.estado, f.posicao INTO v_f
      FROM public.fila_do_estafeta(v_uid) f WHERE f.order_id = NEW.id;
    IF v_f.estado IS DISTINCT FROM 'em_espera' THEN RETURN NEW; END IF;

    INSERT INTO public.fila_avisos_cliente (order_id, driver_uid, posicao)
    VALUES (NEW.id, v_uid, v_f.posicao)
    ON CONFLICT (order_id) DO NOTHING;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    IF v_rows = 0 THEN RETURN NEW; END IF;

    PERFORM public._push_in_app_notification(NEW.user_id, 'order_queue', v_titulo, v_corpo, NEW.id);

    IF COALESCE(public.is_demo_user(NEW.user_id), false) THEN RETURN NEW; END IF;
    v_key := nullif(public._service_role_key(), '');
    v_url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1);
    IF v_key IS NULL OR v_url IS NULL THEN RETURN NEW; END IF;
    PERFORM net.http_post(
      url     := v_url || '/functions/v1/notify-client',
      headers := jsonb_build_object('Content-Type', 'application/json',
                                    'Authorization', 'Bearer ' || v_key),
      body    := jsonb_build_object(
        'clientId', NEW.user_id::text,
        'orderId',  NEW.id::text,
        'type',     'order_status',
        'title',    v_titulo,
        'body',     v_corpo,
        'kind',     'order_queue'));
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'fn_fila_avisar_cliente: %', SQLERRM;
  END;
  RETURN NEW;
END;
$function$;
