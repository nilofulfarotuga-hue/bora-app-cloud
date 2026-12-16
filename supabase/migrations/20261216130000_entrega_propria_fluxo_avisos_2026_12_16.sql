-- entrega-propria, parte 2 (16/12/2026, missão ovos-entrega-propria-2026-12-16) — POR APLICAR (Claude.ai, fora das horas dos pedidos).
--
-- O QUE O DANILO QUER: a loja Ovos Fulfaro entrega ela própria, nunca se chama estafeta. Três horários de
-- entrega (10h–12h, 14h–16h, 18h–20h). 30 minutos antes de cada horário, um aviso com quantas entregas tem e
-- as ruas (push à loja e Telegram ao Danilo). No painel, um ecrã com as entregas e botões "A caminho" e "Entregue".
--
-- O QUE FAZ (nada mexe em preços, comissões nem em como o cliente paga; nenhuma loja sem entrega_propria muda):
--   1. _loja_entrega_propria(restaurant_id): a pergunta "esta loja entrega ela própria?".
--   2. Gatilho a00_entrega_propria_guarda em orders: numa loja com entrega própria, qualquer caminho que tente pôr
--      o pedido em 'callingDriver' ou dar-lhe um estafeta (assigned_driver_id, driver_id, oferta, pré-atribuição) é
--      desfeito e fica registado em order_lifecycle_errors (componente entrega_propria_guarda). Fecha de uma vez
--      partner_mark_ready, partner_sem_resposta_chamar_estafeta, agendados_nao_parceiros_despachar, encomendas por
--      telefone, admin_chamar_estafeta_ja, admin_forcar_chamada, ops/admin_reassign_order, driver_accept_offer e o
--      que vier a existir. As funções mais usadas também passam a responder com um erro claro ('entrega_propria').
--   3. _guard_order_driver_state deixa passar 'onTheWay' e 'delivered' sem estafeta nessas lojas (só nelas).
--   4. entrega_propria_marcar(pedido, 'a_caminho' | 'entregue'): o dono da loja ou o admin avança o pedido. Em
--      dinheiro, 'entregue' fica pago pelo gatilho que já existe (auto_confirm_cod_payment). Sem estafeta, os
--      gatilhos de ganhos/acerto do estafeta saltam sozinhos (já tratavam assigned_driver_id nulo).
--   5. Horários (entrega_propria_janelas, por loja) e avisos (entrega_propria_avisos, um por loja/dia/horário):
--      entrega_propria_avisos_cron() corre de 5 em 5 min; dos 30 min antes do início até ao início do horário,
--      se houver pedidos nesse horário, envia push à loja (notify-partner) e Telegram ao Danilo (fila do porteiro),
--      uma vez só. Sem pedidos não envia nada.
--   6. admin_entregas_proprias(dias): o que o painel mostra — lojas, horários e pedidos de hoje e amanhã.
--   7. O push ao cliente (fn_push_cliente_fase_pedido) passa a dizer à Edge notify-client que é entrega própria,
--      para o texto ser "O teu pedido de … saiu para entrega" e nunca "estafeta a caminho".
--
-- REVERTER: DROP TRIGGER a00_entrega_propria_guarda ON public.orders; DROP FUNCTION entrega_propria_marcar,
--   entrega_propria_avisos_cron, admin_entregas_proprias, _loja_entrega_propria; cron.unschedule('entrega-propria-avisos');
--   repor as definições anteriores das funções trocadas (texto em bkp_fn_*_20261216 que esta migração cria).

-- ── 1) A pergunta ──────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._loja_entrega_propria(p_restaurant_id text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT COALESCE((SELECT r.entrega_propria FROM public.restaurants r WHERE r.id = p_restaurant_id), false)
$function$;
REVOKE ALL ON FUNCTION public._loja_entrega_propria(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._loja_entrega_propria(text) TO authenticated, service_role;

-- ── 2) O gatilho que fecha todos os caminhos ───────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public._entrega_propria_guarda()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_motivo text;
BEGIN
  IF NEW.restaurant_id IS NULL OR NOT public._loja_entrega_propria(NEW.restaurant_id) THEN
    RETURN NEW;
  END IF;
  IF NEW.status = 'callingDriver' THEN
    v_motivo := 'callingDriver';
    -- Fica onde estava (um pedido novo fica 'created'; um que já estava a chamar volta a 'preparing').
    NEW.status := CASE
      WHEN TG_OP = 'UPDATE' AND OLD.status IS DISTINCT FROM 'callingDriver' THEN OLD.status
      WHEN TG_OP = 'UPDATE' THEN 'preparing'
      ELSE 'created'
    END;
  END IF;
  IF NEW.assigned_driver_id IS NOT NULL OR NEW.driver_id IS NOT NULL
     OR NEW.current_driver_offer_id IS NOT NULL OR NEW.preassigned_driver_id IS NOT NULL THEN
    v_motivo := concat_ws(', ', v_motivo, 'estafeta');
    NEW.assigned_driver_id := NULL;
    NEW.driver_id := NULL;
    NEW.current_driver_offer_id := NULL;
    NEW.driver_offer_expires_at := NULL;
    NEW.preassigned_driver_id := NULL;
  END IF;
  IF v_motivo IS NOT NULL THEN
    INSERT INTO public.order_lifecycle_errors (order_id, component, error_message, context)
    VALUES (NEW.id, 'entrega_propria_guarda',
            'loja com entrega propria: ' || v_motivo || ' desfeito (nunca se chama estafeta)',
            jsonb_build_object('op', TG_OP,
                               'origem', COALESCE(current_setting('app.order_transition_source', true), ''),
                               'restaurant_id', NEW.restaurant_id));
  END IF;
  RETURN NEW;
END;
$function$;

-- Corre antes dos outros gatilhos (ordem alfabética): o despacho nunca chega a ver 'callingDriver'.
CREATE OR REPLACE TRIGGER a00_entrega_propria_guarda
  BEFORE INSERT OR UPDATE OF status, assigned_driver_id, driver_id, current_driver_offer_id, preassigned_driver_id
  ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public._entrega_propria_guarda();

-- ── 3) Trocas cirúrgicas nas funções que existem (cada troca confere o texto; guarda a versão antiga) ─
CREATE TABLE IF NOT EXISTS public.bkp_fn_entrega_propria_20261216 (
  funcao text PRIMARY KEY, definicao text NOT NULL, guardado_em timestamptz NOT NULL DEFAULT now());

DO $mig$
DECLARE v_def text; v_new text;
BEGIN
  -- 3a) o guarda do estado do estafeta deixa 'onTheWay'/'delivered' sem estafeta nas lojas de entrega própria
  v_def := pg_get_functiondef('public._guard_order_driver_state()'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('_guard_order_driver_state', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$AND COALESCE(NEW.service_type, '') <> 'takeaway'$$,
    $$AND COALESCE(NEW.service_type, '') <> 'takeaway'
     AND NOT public._loja_entrega_propria(NEW.restaurant_id)  -- 16/12/2026 entrega própria: o dono entrega, sem estafeta$$);
  IF v_new = v_def THEN RAISE EXCEPTION '_guard_order_driver_state: troca falhou'; END IF;
  EXECUTE v_new;

  -- 3b) a loja não consegue "marcar pronto → chamar estafeta"
  v_def := pg_get_functiondef('public.partner_mark_ready(text)'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('partner_mark_ready', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$  IF v_order.status IN ('callingDriver', 'driverAccepted', 'pickedUp', 'onTheWay', 'delivered') THEN$$,
    $$  IF public._loja_entrega_propria(v_order.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'entrega_propria');
  END IF;
  IF v_order.status IN ('callingDriver', 'driverAccepted', 'pickedUp', 'onTheWay', 'delivered') THEN$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'partner_mark_ready: troca falhou'; END IF;
  EXECUTE v_new;

  -- 3c) o ecrã "Chamar estafeta" da loja
  v_def := pg_get_functiondef('public.partner_chamar_estafeta(text, jsonb, text, text, text, double precision, double precision, text, numeric)'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('partner_chamar_estafeta', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$  IF NOT COALESCE(r.is_partner, false) OR r.approval_status <> 'approved'$$,
    $$  IF COALESCE(r.entrega_propria, false) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'entrega_propria');
  END IF;
  IF NOT COALESCE(r.is_partner, false) OR r.approval_status <> 'approved'$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'partner_chamar_estafeta: troca falhou'; END IF;
  EXECUTE v_new;

  -- 3d) painel: "Chamar estafeta já" das encomendas por telefone
  v_def := pg_get_functiondef('public.admin_chamar_estafeta_ja(text)'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('admin_chamar_estafeta_ja', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$  select status into v_status from public.orders where id = p_order_id;$$,
    $$  select status into v_status from public.orders where id = p_order_id;
  if public._loja_entrega_propria(e.restaurant_id) then
    return jsonb_build_object('ok', false, 'motivo', 'loja_entrega_propria');
  end if;$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'admin_chamar_estafeta_ja: troca falhou'; END IF;
  EXECUTE v_new;

  -- 3e) o relógio dos agendados não parceiros também não toca nestas lojas
  v_def := pg_get_functiondef('public.agendados_nao_parceiros_despachar()'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('agendados_nao_parceiros_despachar', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$       and not (service_type = 'restaurant' and coalesce(is_partner_store, false))$$,
    $$       and not (service_type = 'restaurant' and coalesce(is_partner_store, false))
       and not public._loja_entrega_propria(restaurant_id)$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'agendados_nao_parceiros_despachar: troca falhou'; END IF;
  EXECUTE v_new;

  -- 3f) o push ao cliente diz que é entrega própria (texto na Edge notify-client) e salta quando
  --     entrega_propria_marcar já avisou (sem avisos a dobrar)
  v_def := pg_get_functiondef('public.fn_push_cliente_fase_pedido()'::regprocedure);
  INSERT INTO public.bkp_fn_entrega_propria_20261216 (funcao, definicao) VALUES ('fn_push_cliente_fase_pedido', v_def) ON CONFLICT DO NOTHING;
  v_new := replace(v_def,
    $$'driverName', coalesce(v_driver, '')$$,
    $$'driverName', coalesce(v_driver, ''),
        'entregaPropria', public._loja_entrega_propria(NEW.restaurant_id)$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'fn_push_cliente_fase_pedido: troca 0 falhou'; END IF;
  v_def := v_new;
  v_new := replace(v_def,
    $$  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;$$,
    $$  IF NEW.user_id IS NULL THEN RETURN NEW; END IF;
  IF COALESCE(current_setting('app.entrega_propria_push_feito', true), '') = 'true' THEN RETURN NEW; END IF;$$);
  IF v_new = v_def THEN RAISE EXCEPTION 'fn_push_cliente_fase_pedido: troca 1 falhou'; END IF;
  EXECUTE v_new;
END $mig$;

-- ── 4) O dono (ou o admin) avança o pedido: "a caminho" e "entregue" ───────────────────────────
-- "ovos" para a loja dos ovos; nas outras, o nome da loja.
CREATE OR REPLACE FUNCTION public._entrega_propria_produto(p_vendor text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT CASE WHEN lower(COALESCE(p_vendor, '')) LIKE '%ovo%' THEN 'ovos'
              ELSE COALESCE(NULLIF(p_vendor, ''), 'a loja') END
$function$;

CREATE OR REPLACE FUNCTION public.entrega_propria_marcar(p_order_id text, p_acao text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
  v_dono boolean;
  v_admin boolean;
  v_novo text;
  v_n integer;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'auth_required'); END IF;
  IF p_acao NOT IN ('a_caminho', 'entregue') THEN RETURN jsonb_build_object('ok', false, 'error', 'acao_invalida'); END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'error', 'order_not_found'); END IF;
  IF NOT public._loja_entrega_propria(o.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_entrega_propria');
  END IF;
  v_admin := public.is_admin();
  v_dono := v_admin OR EXISTS (SELECT 1 FROM public.restaurants r
                                WHERE r.id = o.restaurant_id AND (r.user_id = v_uid OR r.user_ = v_uid));
  IF NOT v_dono THEN RETURN jsonb_build_object('ok', false, 'error', 'forbidden'); END IF;
  IF o.status IN ('cancelled', 'rejected') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'estado_invalido', 'status', o.status);
  END IF;

  IF p_acao = 'a_caminho' THEN
    IF o.status = 'onTheWay' THEN RETURN jsonb_build_object('ok', true, 'status', o.status, 'idempotent', true); END IF;
    IF o.status = 'delivered' THEN RETURN jsonb_build_object('ok', false, 'error', 'ja_entregue'); END IF;
    IF o.status NOT IN ('created', 'preparing') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'estado_invalido', 'status', o.status);
    END IF;
    v_novo := 'onTheWay';
  ELSE
    IF o.status = 'delivered' THEN RETURN jsonb_build_object('ok', true, 'status', o.status, 'idempotent', true); END IF;
    IF o.status NOT IN ('created', 'preparing', 'onTheWay') THEN
      RETURN jsonb_build_object('ok', false, 'error', 'estado_invalido', 'status', o.status);
    END IF;
    v_novo := 'delivered';
  END IF;

  -- Pago na app (cartão/MB Way) só avança depois de o valor estar confirmado; em dinheiro segue.
  IF COALESCE(o.payment_method, 'cash') <> 'cash'
     AND COALESCE(o.payment_status, '') NOT IN ('paid', 'authorized') THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pagamento_por_confirmar', 'payment_status', o.payment_status);
  END IF;

  PERFORM set_config('app.order_transition_source', 'entrega_propria_marcar', true);
  -- O aviso ao cliente sai daqui, com o texto certo; o gatilho geral (fn_push_cliente_fase_pedido) salta.
  PERFORM set_config('app.entrega_propria_push_feito', 'true', true);
  UPDATE public.orders
     SET status = v_novo,
         delivered_at = CASE WHEN v_novo = 'delivered' THEN now() ELSE delivered_at END
   WHERE id = o.id AND status = o.status;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  IF v_n <> 1 THEN RETURN jsonb_build_object('ok', false, 'error', 'concurrent_transition'); END IF;

  -- Só ESTE cliente é avisado (adendo do Danilo 16/12 11:13): assina Bora, sem o nome de quem entrega.
  BEGIN
    IF v_novo = 'onTheWay' THEN
      PERFORM public._pedido_avisar_cliente(o.id, 'entrega_propria_saiu', 'Bora',
        'A tua encomenda de ' || public._entrega_propria_produto(o.vendor_name) || ' está a caminho.');
    ELSE
      PERFORM public._pedido_avisar_cliente(o.id, 'entrega_propria_entregue', 'Bora',
        'A tua encomenda de ' || public._entrega_propria_produto(o.vendor_name) || ' foi entregue. Obrigado!');
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'entrega_propria_marcar aviso %: %', o.id, sqlerrm;
  END;

  INSERT INTO public.admin_audit_log (admin_id, admin_email, action, entity_type, entity_id_text, details)
  VALUES (v_uid, (SELECT u.email FROM auth.users u WHERE u.id = v_uid), 'entrega_propria_' || p_acao, 'order', p_order_id,
          jsonb_build_object('restaurant_id', o.restaurant_id, 'de', o.status, 'para', v_novo,
                             'por', CASE WHEN v_admin THEN 'admin' ELSE 'dono da loja' END,
                             'payment_method', o.payment_method));
  RETURN jsonb_build_object('ok', true, 'status', v_novo);
END;
$function$;
REVOKE ALL ON FUNCTION public.entrega_propria_marcar(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.entrega_propria_marcar(text, text) TO authenticated, service_role;

-- A posição ao vivo de quem entrega (adendo 16/12 11:13): o telemóvel onde se carregou "A caminho" envia a
-- posição a cada ~10 s para orders.driver_lat/driver_lng — o mesmo campo que o mapa do cliente já lê quando
-- não há canal de estafeta. Só com o pedido 'onTheWay' e até 90 min depois de ter saído.
CREATE OR REPLACE FUNCTION public.entrega_propria_posicao(p_order_id text, p_lat double precision, p_lng double precision)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  o public.orders%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RETURN jsonb_build_object('ok', false, 'error', 'auth_required'); END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR abs(p_lat) > 90 OR abs(p_lng) > 180 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'posicao_invalida');
  END IF;
  SELECT * INTO o FROM public.orders WHERE id = p_order_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'error', 'order_not_found'); END IF;
  IF NOT public._loja_entrega_propria(o.restaurant_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'nao_e_entrega_propria');
  END IF;
  IF NOT (public.is_admin() OR EXISTS (SELECT 1 FROM public.restaurants r
                                        WHERE r.id = o.restaurant_id AND (r.user_id = v_uid OR r.user_ = v_uid))) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'forbidden');
  END IF;
  IF o.status <> 'onTheWay' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'estado_invalido', 'status', o.status);
  END IF;
  IF COALESCE(o.status_updated_at, o.created_at) < now() - interval '90 minutes' THEN
    RETURN jsonb_build_object('ok', false, 'error', 'expirou');
  END IF;
  UPDATE public.orders SET driver_lat = p_lat, driver_lng = p_lng WHERE id = o.id AND status = 'onTheWay';
  RETURN jsonb_build_object('ok', true);
END;
$function$;
REVOKE ALL ON FUNCTION public.entrega_propria_posicao(text, double precision, double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.entrega_propria_posicao(text, double precision, double precision) TO authenticated, service_role;

-- ── 5) Horários e avisos ───────────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS public.entrega_propria_janelas (
  id            bigserial PRIMARY KEY,
  restaurant_id text NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  nome          text NOT NULL,
  inicio        time NOT NULL,
  fim           time NOT NULL,
  ordem         integer NOT NULL DEFAULT 1,
  ativa         boolean NOT NULL DEFAULT true,
  UNIQUE (restaurant_id, inicio)
);
ALTER TABLE public.entrega_propria_janelas ENABLE ROW LEVEL SECURITY;
-- Toda a gente com sessão lê os horários (o cliente vê "Entrega entre as 14h e as 16h"); escrever é só pelo servidor.
CREATE POLICY entrega_propria_janelas_ler ON public.entrega_propria_janelas FOR SELECT TO authenticated USING (true);

INSERT INTO public.entrega_propria_janelas (restaurant_id, nome, inicio, fim, ordem) VALUES
  ('ovos-frescos-guarda', 'Manhã', '10:00', '12:00', 1),
  ('ovos-frescos-guarda', 'Tarde', '14:00', '16:00', 2),
  ('ovos-frescos-guarda', 'Noite', '18:00', '20:00', 3)
ON CONFLICT (restaurant_id, inicio) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.entrega_propria_avisos (
  id            bigserial PRIMARY KEY,
  restaurant_id text NOT NULL,
  dia           date NOT NULL,
  janela_inicio time NOT NULL,
  n_pedidos     integer NOT NULL,
  ruas          text,
  titulo        text,
  texto         text,
  enviado_em    timestamptz NOT NULL DEFAULT now(),
  push_http_id  bigint,
  telegram      boolean NOT NULL DEFAULT false,
  UNIQUE (restaurant_id, dia, janela_inicio)
);
ALTER TABLE public.entrega_propria_avisos ENABLE ROW LEVEL SECURITY;

-- "Rua dos Amores B1, Guarda, Portugal, b1 reschao esq" -> "Rua dos Amores B1"
CREATE OR REPLACE FUNCTION public._entrega_propria_rua(p_street text, p_address text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  SELECT COALESCE(NULLIF(btrim(split_part(COALESCE(NULLIF(btrim(p_street), ''), p_address, ''), ',', 1)), ''), 'morada por confirmar')
$function$;

-- O horário (da loja) em que cai um instante; sem horários cadastrados, a hora cheia até +2h.
CREATE OR REPLACE FUNCTION public.entrega_propria_janela_de(p_restaurant_id text, p_quando timestamptz)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_t time; j record;
BEGIN
  IF p_quando IS NULL THEN RETURN NULL; END IF;
  v_t := (p_quando AT TIME ZONE 'Europe/Lisbon')::time;
  SELECT * INTO j FROM public.entrega_propria_janelas
   WHERE restaurant_id = p_restaurant_id AND ativa AND v_t >= inicio AND v_t < fim
   ORDER BY inicio LIMIT 1;
  IF FOUND THEN
    RETURN jsonb_build_object('nome', j.nome, 'inicio', to_char(j.inicio, 'HH24:MI'), 'fim', to_char(j.fim, 'HH24:MI'));
  END IF;
  RETURN jsonb_build_object('nome', '', 'inicio', to_char(date_trunc('hour', v_t::interval), 'HH24:MI'),
                            'fim', to_char(date_trunc('hour', v_t::interval) + interval '2 hours', 'HH24:MI'));
END;
$function$;
GRANT EXECUTE ON FUNCTION public.entrega_propria_janela_de(text, timestamptz) TO authenticated, service_role;

-- p_agora só existe para a prova (Postgres em memória): o cron chama sem argumentos.
CREATE OR REPLACE FUNCTION public.entrega_propria_avisos_cron(p_agora timestamptz DEFAULT now())
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  r record; j record;
  v_dia  date := (p_agora AT TIME ZONE 'Europe/Lisbon')::date;
  v_hora time := (p_agora AT TIME ZONE 'Europe/Lisbon')::time;
  v_ini timestamptz; v_fim timestamptz;
  v_n integer; v_ruas text; v_tit text; v_txt text;
  v_url text; v_key text; v_req bigint;
  v_feitos integer := 0;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT decrypted_secret INTO v_url FROM vault.decrypted_secrets WHERE name = 'project_url' LIMIT 1;
  SELECT decrypted_secret INTO v_key FROM vault.decrypted_secrets WHERE name = 'service_role_key' LIMIT 1;

  FOR r IN SELECT id, name FROM public.restaurants WHERE entrega_propria LOOP
    FOR j IN SELECT * FROM public.entrega_propria_janelas WHERE restaurant_id = r.id AND ativa ORDER BY inicio LOOP
      -- Só dos 30 minutos antes do início até ao início do horário.
      CONTINUE WHEN v_hora < j.inicio - interval '30 minutes' OR v_hora >= j.inicio;
      v_ini := (v_dia + j.inicio) AT TIME ZONE 'Europe/Lisbon';
      v_fim := (v_dia + j.fim) AT TIME ZONE 'Europe/Lisbon';
      SELECT count(*)::int,
             string_agg(public._entrega_propria_rua(o.dropoff_street, o.dropoff_address), ', ' ORDER BY o.scheduled_for, o.created_at)
        INTO v_n, v_ruas
        FROM public.orders o
       WHERE o.restaurant_id = r.id
         AND o.status IN ('created', 'preparing', 'onTheWay')
         AND NOT COALESCE(o.is_test_order, false)
         AND o.scheduled_for >= v_ini AND o.scheduled_for < v_fim;
      CONTINUE WHEN COALESCE(v_n, 0) = 0;

      v_tit := r.name || ' — ' || j.nome || ' ' || to_char(j.inicio, 'HH24') || 'h–' || to_char(j.fim, 'HH24') || 'h';
      v_txt := v_n || CASE WHEN v_n = 1 THEN ' entrega: ' ELSE ' entregas: ' END || v_ruas;

      INSERT INTO public.entrega_propria_avisos (restaurant_id, dia, janela_inicio, n_pedidos, ruas, titulo, texto)
      VALUES (r.id, v_dia, j.inicio, v_n, v_ruas, v_tit, v_txt)
      ON CONFLICT (restaurant_id, dia, janela_inicio) DO NOTHING;
      CONTINUE WHEN NOT FOUND;   -- já avisado hoje para este horário

      -- Push à loja (o mesmo caminho dos outros avisos ao parceiro).
      BEGIN
        IF v_url IS NOT NULL AND v_key IS NOT NULL THEN
          SELECT net.http_post(
            url := v_url || '/functions/v1/notify-partner',
            headers := jsonb_build_object('Authorization', 'Bearer ' || v_key, 'Content-Type', 'application/json'),
            body := jsonb_build_object('restaurantId', r.id, 'kind', 'entrega_propria_janela',
                                       'customTitle', v_tit, 'customBody', v_txt, 'items', v_txt))
            INTO v_req;
          UPDATE public.entrega_propria_avisos SET push_http_id = v_req
           WHERE restaurant_id = r.id AND dia = v_dia AND janela_inicio = j.inicio;
        END IF;
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'entrega_propria_avisos_cron push %: %', r.id, sqlerrm;
      END;

      -- Telegram ao Danilo pela fila do porteiro (o porteiro da VPS envia texto e voz).
      BEGIN
        INSERT INTO public.porteiro_entrada (origem, nivel, texto)
        VALUES ('entrega-propria', 'INFO', v_tit || ': ' || v_txt);
        UPDATE public.entrega_propria_avisos SET telegram = true
         WHERE restaurant_id = r.id AND dia = v_dia AND janela_inicio = j.inicio;
      EXCEPTION WHEN OTHERS THEN
        RAISE NOTICE 'entrega_propria_avisos_cron porteiro %: %', r.id, sqlerrm;
      END;
      v_feitos := v_feitos + 1;
    END LOOP;
  END LOOP;
  RETURN v_feitos;
END;
$function$;
REVOKE ALL ON FUNCTION public.entrega_propria_avisos_cron(timestamptz) FROM PUBLIC, anon, authenticated;

SELECT cron.schedule('entrega-propria-avisos', '*/5 * * * *', 'select public.entrega_propria_avisos_cron()')
 WHERE NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'entrega-propria-avisos');

-- ── 6) O que o painel mostra ───────────────────────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.admin_entregas_proprias(p_dias integer DEFAULT 2)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_admin boolean := public.is_admin();
  v_dia date := (now() AT TIME ZONE 'Europe/Lisbon')::date;
  v_de timestamptz := (v_dia::timestamp) AT TIME ZONE 'Europe/Lisbon';
  v_ate timestamptz := ((v_dia + GREATEST(COALESCE(p_dias, 2), 1))::timestamp) AT TIME ZONE 'Europe/Lisbon';
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'auth_required' USING ERRCODE = '42501'; END IF;
  RETURN jsonb_build_object(
    'hoje', v_dia,
    'lojas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'nome', r.name, 'morada', r.address, 'lat', r.lat, 'lng', r.lng,
               'janelas', COALESCE((SELECT jsonb_agg(jsonb_build_object('nome', j.nome,
                             'inicio', to_char(j.inicio, 'HH24:MI'), 'fim', to_char(j.fim, 'HH24:MI')) ORDER BY j.inicio)
                           FROM public.entrega_propria_janelas j WHERE j.restaurant_id = r.id AND j.ativa), '[]'::jsonb))
             ORDER BY r.name)
        FROM public.restaurants r
       WHERE r.entrega_propria
         AND (v_admin OR r.user_id = v_uid OR r.user_ = v_uid)), '[]'::jsonb),
    'pedidos', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', o.id, 'restaurant_id', o.restaurant_id, 'loja', r.name, 'status', o.status,
               'scheduled_for', o.scheduled_for, 'created_at', o.created_at,
               'janela', public.entrega_propria_janela_de(o.restaurant_id, COALESCE(o.scheduled_for, o.created_at)),
               'customer_name', o.customer_name, 'client_phone', o.client_phone,
               'dropoff_address', COALESCE(NULLIF(o.dropoff_address, ''), o.dropoff_street),
               'dropoff_lat', o.dropoff_lat, 'dropoff_lng', o.dropoff_lng,
               'items', o.items, 'total', COALESCE(o.customer_total, o.total, o.price),
               'cash_total_due', o.cash_total_due, 'payment_method', o.payment_method,
               'payment_status', o.payment_status, 'delivered_at', o.delivered_at,
               'customer_notes', o.customer_notes, 'is_test', COALESCE(o.is_test_order, false))
             ORDER BY COALESCE(o.scheduled_for, o.created_at), o.created_at)
        FROM public.orders o
        JOIN public.restaurants r ON r.id = o.restaurant_id
       WHERE r.entrega_propria
         AND (v_admin OR r.user_id = v_uid OR r.user_ = v_uid)
         AND o.status NOT IN ('cancelled', 'rejected')
         AND COALESCE(o.scheduled_for, o.created_at) >= v_de
         AND COALESCE(o.scheduled_for, o.created_at) < v_ate), '[]'::jsonb),
    'avisos', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('restaurant_id', a.restaurant_id, 'dia', a.dia,
               'janela_inicio', to_char(a.janela_inicio, 'HH24:MI'), 'n_pedidos', a.n_pedidos,
               'titulo', a.titulo, 'texto', a.texto, 'enviado_em', a.enviado_em, 'telegram', a.telegram)
             ORDER BY a.enviado_em DESC)
        FROM public.entrega_propria_avisos a
        JOIN public.restaurants r ON r.id = a.restaurant_id
       WHERE a.dia >= v_dia - 1 AND (v_admin OR r.user_id = v_uid OR r.user_ = v_uid)), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_entregas_proprias(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_entregas_proprias(integer) TO authenticated, service_role;

NOTIFY pgrst, 'reload schema';
