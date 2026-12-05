-- =============================================================================
-- Relatório semanal ao parceiro (segunda de manhã) — missão
-- parceiros-fidelidade-relatorio-2026-12-05, BLOCO A. Ordem do Danilo (05/12/2026
-- 08:29 e 08:47, por voz): "o relatório pelo WhatsApp… o Jyosmi tem que mandar em inglês".
--
-- O que este ficheiro faz (nada aqui mexe em dinheiro: só LÊ as mesmas contas que o
-- parceiro já vê na app):
--   1. restaurants.relatorio_semanal_ligado — interruptor por loja (receber ou não).
--   2. platform_settings.partner_weekly_report_enabled — interruptor geral.
--   3. partner_weekly_report_log — o que se enviou (ou pré-visualizou) a cada loja.
--   4. partner_weekly_report_data(loja, semana) — os números da semana, tirados das
--      MESMAS funções da app do parceiro:
--        · pedidos / parte da loja / acerto (líquido + sentido) = partner_weekly_settlements
--          (semana fechada, como no histórico de partner_my_weekly_closeout) ou
--          compute_partner_weekly_settlement (semana sem fecho, como a "semana em curso");
--        · vendas = _parceiro_vendas_semana (a mesma conta de partner_my_weekly_closeout e
--          extrato_parceiro);
--        · prato mais vendido = a contagem "pedidas" de partner_funil_pratos (quantidade
--          por productId nos itens), só que na janela da semana;
--        · vistas de cada prato = product_view_daily (a mesma tabela do funil).
--   5. Painel admin (PT-BR): admin_relatorio_semanal_lojas (lista + última mensagem) e
--      admin_relatorio_semanal_ligar (liga/desliga por loja, com auditoria).
--   6. Números de WhatsApp dados pelo Danilo a 05/12 08:47 (Boom! Burger = Emanuel;
--      Farmácia da Sé e Farmácia Teixeira = Rita Grilo).
--
-- NÃO usa a fila whatsapp_saida (parada por ordem do Danilo). O envio é feito pela
-- Edge Function partner-weekly-report (email pela Resend, como o weekly-closeout-digest).
-- =============================================================================

-- 1. Interruptor por loja ------------------------------------------------------
ALTER TABLE public.restaurants
  ADD COLUMN IF NOT EXISTS relatorio_semanal_ligado boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN public.restaurants.relatorio_semanal_ligado IS
  'Relatório semanal ao parceiro (segunda de manhã): true = recebe. Liga/desliga no painel admin. Missão parceiros-fidelidade-relatorio-2026-12-05.';

-- 2. Interruptor geral ---------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('partner_weekly_report_enabled', 'true'::jsonb,
        'Relatório semanal às lojas parceiras (segunda de manhã, por email; WhatsApp quando houver canal). Desligar = ninguém recebe.',
        'parceiros')
ON CONFLICT (key) DO NOTHING;

-- 3. Registo ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_weekly_report_log (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id    text NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  week_start_at timestamptz NOT NULL,
  week_end_at   timestamptz NOT NULL,
  modo          text NOT NULL CHECK (modo IN ('envio', 'teste', 'previa')),
  canal         text NOT NULL CHECK (canal IN ('email', 'whatsapp', 'nenhum')),
  destino       text,
  idioma        text NOT NULL DEFAULT 'pt' CHECK (idioma IN ('pt', 'en')),
  estado        text NOT NULL CHECK (estado IN ('enviado', 'falhou', 'saltado', 'previa')),
  motivo        text,
  assunto       text,
  texto         text,
  html          text,
  dados         jsonb,
  resend_id     text,
  enviado_em    timestamptz,
  pedido_por    uuid,
  created_at    timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS partner_weekly_report_log_loja_semana
  ON public.partner_weekly_report_log (partner_id, week_start_at DESC, created_at DESC);

ALTER TABLE public.partner_weekly_report_log ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS partner_weekly_report_log_admin_le ON public.partner_weekly_report_log;
CREATE POLICY partner_weekly_report_log_admin_le ON public.partner_weekly_report_log
  FOR SELECT TO authenticated USING (public.is_admin());

REVOKE ALL ON public.partner_weekly_report_log FROM anon;
GRANT SELECT ON public.partner_weekly_report_log TO authenticated;

-- 4. Os números da semana ------------------------------------------------------
-- p_week_start: qualquer instante dentro da semana pedida; NULL = a semana passada
-- (a que fechou na segunda às 00:05, job close-weekly-settlements).
CREATE OR REPLACE FUNCTION public.partner_weekly_report_data(
  p_restaurant_id text,
  p_week_start    timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_caller   uuid := auth.uid();
  v_ref      timestamptz;
  v_b        record;
  v_prev_b   record;
  v_s        record;
  v_c        jsonb;
  v_fonte    text;
  v_pedidos  int := 0;
  v_share    numeric := 0;
  v_liquido  numeric := 0;
  v_sentido  text := 'zero';
  v_estado   text;
  v_embal    numeric := 0;
  v_dinheiro numeric := 0;
  v_vendas   numeric := 0;
  v_reais    int := 0;
  v_prev     int := 0;
  v_pratos   jsonb;
  v_hora     jsonb;
  v_r        record;
BEGIN
  -- Só o servidor (cron/Edge Function, sem sessão) ou um admin. Nunca o anon nem outra loja.
  IF v_caller IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  SELECT r.id, r.name, r.is_partner, r.partner_lang, r.email, r.whatsapp, r.phone,
         r.relatorio_semanal_ligado, r.coming_soon, r.is_active_admin, r.approval_status
    INTO v_r
    FROM public.restaurants r WHERE r.id = p_restaurant_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  END IF;

  v_ref := COALESCE(p_week_start,
                    (SELECT b.week_start FROM public.driver_settlement_week_bounds(now()) b) - interval '7 days');
  SELECT * INTO v_b FROM public.driver_settlement_week_bounds(v_ref);
  SELECT * INTO v_prev_b FROM public.driver_settlement_week_bounds(v_b.week_start - interval '7 days');

  -- Acerto: a semana fechada manda (é o que a loja vê no histórico); sem fecho, a mesma
  -- conta da "semana em curso" da app.
  SELECT * INTO v_s FROM public.partner_weekly_settlements s
   WHERE s.partner_id = p_restaurant_id AND s.week_start_at = v_b.week_start
   ORDER BY s.created_at DESC LIMIT 1;
  IF FOUND THEN
    v_fonte    := 'partner_weekly_settlements';
    v_pedidos  := COALESCE(v_s.total_orders, 0);
    v_share    := COALESCE(v_s.partner_share, 0);
    v_liquido  := COALESCE(v_s.net_balance, 0);
    v_sentido  := COALESCE(v_s.direction, 'zero');
    v_estado   := v_s.status;
    v_embal    := COALESCE(v_s.embalagem_total, 0);
    v_dinheiro := COALESCE(v_s.cash_kept_by_partner, 0);
  ELSE
    v_c := public.compute_partner_weekly_settlement(p_restaurant_id, v_b.week_start, false);
    v_fonte    := 'compute_partner_weekly_settlement';
    v_pedidos  := COALESCE((v_c->>'total_orders')::int, 0);
    v_share    := COALESCE((v_c->>'partner_share')::numeric, 0);
    v_liquido  := COALESCE((v_c->>'net_balance')::numeric, 0);
    v_sentido  := COALESCE(v_c->>'direction', 'zero');
    v_estado   := NULL;
    v_embal    := COALESCE((v_c->>'embalagem_total')::numeric, 0);
    v_dinheiro := COALESCE((v_c->>'cash_kept_by_partner')::numeric, 0);
  END IF;
  v_vendas := COALESCE(public._parceiro_vendas_semana(v_share, p_restaurant_id, v_b.week_start, v_b.week_end), 0);

  -- Pedidos a sério (sem pedidos de teste) feitos com a loja JÁ parceira: é isto que
  -- decide se há relatório. Pedidos de quando a loja ainda não era parceira (ex.: Jyosmi
  -- antes de 02/12) não contam, senão ia um relatório com vendas a zero.
  SELECT COUNT(*) INTO v_reais
    FROM public.orders o
   WHERE o.restaurant_id = p_restaurant_id
     AND o.status = 'delivered'
     AND COALESCE(o.is_test_order, false) = false
     AND (COALESCE(o.is_partner_store, false)
          OR public.pedido_parceiro_chamou(o.is_partner_store, o.order_type, o.user_id))
     AND o.delivered_at >= v_b.week_start AND o.delivered_at <= v_b.week_end;

  -- Semana anterior (para a dica): a mesma conta.
  SELECT COALESCE(
           (SELECT s.total_orders FROM public.partner_weekly_settlements s
             WHERE s.partner_id = p_restaurant_id AND s.week_start_at = v_prev_b.week_start
             ORDER BY s.created_at DESC LIMIT 1),
           (public.compute_partner_weekly_settlement(p_restaurant_id, v_prev_b.week_start, false)->>'total_orders')::int,
           0)
    INTO v_prev;

  -- Pratos: quantidade pedida (regra de partner_funil_pratos) + vistas da semana.
  WITH pedidas AS (
    SELECT (i.item ->> 'productId') AS pid,
           MAX(i.item ->> 'name') AS nome_item,
           SUM(COALESCE(NULLIF(i.item ->> 'quantity', '')::numeric, 1))::bigint AS n
      FROM public.orders o
     CROSS JOIN LATERAL jsonb_array_elements(o.items) AS i(item)
     WHERE o.restaurant_id = p_restaurant_id
       AND jsonb_typeof(o.items) = 'array'
       AND o.status = 'delivered'
       AND o.delivered_at >= v_b.week_start AND o.delivered_at <= v_b.week_end
     GROUP BY 1
  ), vistas AS (
    SELECT v.product_id AS pid, COUNT(*)::bigint AS n
      FROM public.product_view_daily v
     WHERE v.restaurant_id = p_restaurant_id
       AND v.day >= (v_b.week_start AT TIME ZONE 'Europe/Lisbon')::date
       AND v.day <= (v_b.week_end AT TIME ZONE 'Europe/Lisbon')::date
     GROUP BY 1
  ), juntos AS (
    SELECT COALESCE(pe.pid, vi.pid) AS pid,
           COALESCE(p.name, pe.nome_item, '') AS nome,
           COALESCE(pe.n, 0) AS pedidos,
           COALESCE(vi.n, 0) AS vistas,
           COALESCE(p.id IS NOT NULL AND p.id = (SELECT r2.produto_destaque_id FROM public.restaurants r2 WHERE r2.id = p_restaurant_id), false) AS em_destaque
      FROM pedidas pe
      FULL JOIN vistas vi ON vi.pid = pe.pid
      LEFT JOIN public.products p ON p.id = COALESCE(pe.pid, vi.pid)
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'product_id', j.pid, 'nome', j.nome, 'pedidos', j.pedidos,
           'vistas', j.vistas, 'em_destaque', j.em_destaque)
           ORDER BY j.pedidos DESC, j.vistas DESC, j.nome), '[]'::jsonb)
    INTO v_pratos
    FROM (SELECT * FROM juntos WHERE nome <> '' ORDER BY pedidos DESC, vistas DESC, nome LIMIT 15) j;

  -- Hora com mais pedidos (hora de Lisboa).
  SELECT jsonb_build_object('hora', h.hora, 'pedidos', h.n)
    INTO v_hora
    FROM (SELECT EXTRACT(HOUR FROM (o.delivered_at AT TIME ZONE 'Europe/Lisbon'))::int AS hora, COUNT(*) AS n
            FROM public.orders o
           WHERE o.restaurant_id = p_restaurant_id
             AND o.status = 'delivered'
             AND o.delivered_at >= v_b.week_start AND o.delivered_at <= v_b.week_end
           GROUP BY 1 ORDER BY 2 DESC, 1 LIMIT 1) h;

  RETURN jsonb_build_object(
    'ok', true,
    'loja', jsonb_build_object(
      'id', v_r.id, 'nome', v_r.name, 'idioma', CASE WHEN v_r.partner_lang = 'en' THEN 'en' ELSE 'pt' END,
      'email', NULLIF(trim(COALESCE(v_r.email, '')), ''),
      'whatsapp', NULLIF(trim(COALESCE(v_r.whatsapp, '')), ''),
      'is_partner', COALESCE(v_r.is_partner, false),
      'ativa', COALESCE(v_r.is_active_admin, true) AND v_r.approval_status = 'approved',
      'coming_soon', COALESCE(v_r.coming_soon, false),
      'relatorio_ligado', COALESCE(v_r.relatorio_semanal_ligado, true)),
    'semana', jsonb_build_object(
      'inicio', v_b.week_start, 'fim', v_b.week_end,
      'inicio_txt', to_char(v_b.week_start AT TIME ZONE 'Europe/Lisbon', 'DD/MM'),
      'fim_txt', to_char(v_b.week_end AT TIME ZONE 'Europe/Lisbon', 'DD/MM')),
    'fonte_acerto', v_fonte,
    'pedidos', v_pedidos,
    'pedidos_reais', v_reais,
    'pedidos_semana_anterior', v_prev,
    'vendas', ROUND(v_vendas, 2),
    'parte_loja', ROUND(v_share, 2),
    'embalagem', ROUND(v_embal, 2),
    'recebido_em_mao', ROUND(v_dinheiro, 2),
    'acerto_liquido', ROUND(v_liquido, 2),
    'acerto_sentido', v_sentido,
    'acerto_estado', v_estado,
    'pratos', v_pratos,
    'hora_pico', v_hora
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.partner_weekly_report_data(text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_weekly_report_data(text, timestamptz) TO authenticated, service_role;

-- Lojas a quem o relatório se destina (o cron percorre esta lista).
CREATE OR REPLACE FUNCTION public.partner_weekly_report_lojas()
RETURNS TABLE(partner_id text, nome text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT r.id, r.name
    FROM public.restaurants r
   WHERE COALESCE(r.is_partner, false)
     AND r.approval_status = 'approved'
     AND COALESCE(r.is_active_admin, true)
     AND COALESCE(r.relatorio_semanal_ligado, true)
   ORDER BY r.name;
$function$;

REVOKE ALL ON FUNCTION public.partner_weekly_report_lojas() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.partner_weekly_report_lojas() TO service_role;

-- 5. Painel admin ----------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_relatorio_semanal_lojas()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'geral_ligado', COALESCE((SELECT (ps.value)::text = 'true' FROM public.platform_settings ps
                               WHERE ps.key = 'partner_weekly_report_enabled'), true),
    'lojas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'partner_id', r.id, 'nome', r.name,
               'idioma', CASE WHEN r.partner_lang = 'en' THEN 'en' ELSE 'pt' END,
               'email', r.email, 'whatsapp', r.whatsapp,
               'ligado', COALESCE(r.relatorio_semanal_ligado, true),
               'ultima', (SELECT jsonb_build_object(
                                   'id', l.id, 'modo', l.modo, 'canal', l.canal, 'destino', l.destino,
                                   'estado', l.estado, 'motivo', l.motivo, 'assunto', l.assunto,
                                   'texto', l.texto, 'semana', to_char(l.week_start_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM')
                                     || '–' || to_char(l.week_end_at AT TIME ZONE 'Europe/Lisbon', 'DD/MM'),
                                   'week_start', l.week_start_at,
                                   'quando', COALESCE(l.enviado_em, l.created_at))
                            FROM public.partner_weekly_report_log l
                           WHERE l.partner_id = r.id
                           ORDER BY l.created_at DESC LIMIT 1))
             ORDER BY r.name)
        FROM public.restaurants r
       WHERE COALESCE(r.is_partner, false) AND r.approval_status = 'approved'), '[]'::jsonb)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_relatorio_semanal_lojas() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_relatorio_semanal_lojas() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_relatorio_semanal_ligar(p_partner_id text, p_ligado boolean)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_antes boolean;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT relatorio_semanal_ligado INTO v_antes FROM public.restaurants WHERE id = p_partner_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'loja_inexistente');
  END IF;
  UPDATE public.restaurants SET relatorio_semanal_ligado = COALESCE(p_ligado, true) WHERE id = p_partner_id;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'relatorio_semanal_ligar', 'restaurant', p_partner_id,
          jsonb_build_object('antes', v_antes, 'depois', COALESCE(p_ligado, true)));
  RETURN jsonb_build_object('ok', true, 'partner_id', p_partner_id, 'ligado', COALESCE(p_ligado, true));
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_relatorio_semanal_ligar(text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_relatorio_semanal_ligar(text, boolean) TO authenticated;

-- 6. Números de WhatsApp (Danilo, 05/12/2026 08:47) -----------------------------
-- Só preenche onde está vazio: não pisa um número que alguém já tenha posto.
-- Boom! Burger: a 05/12 o campo já tinha +351966810585 (WhatsApp pessoal do Emanuel, o
-- número com que o robô da loja fala com ele). Fica como está; o Danilo decide se troca
-- para o +351923177918 (telefone público da loja).
UPDATE public.restaurants SET whatsapp = '+351923177918'
 WHERE id = 'boom-burger-guarda' AND NULLIF(trim(COALESCE(whatsapp, '')), '') IS NULL;
UPDATE public.restaurants SET whatsapp = '+351966272229'
 WHERE id IN ('farmacia-se-guarda', 'farmacia-teixeira-guarda') AND NULLIF(trim(COALESCE(whatsapp, '')), '') IS NULL;

-- 7. Agendamento: segunda às 9h de Lisboa ------------------------------------------
-- O pg_cron corre em UTC: dispara às 08 e 09 UTC e a Edge Function só deixa passar a
-- que cai às 9h de Lisboa (inverno e verão). Mesmo molde do monthly-partner-statement.
-- APLICAR SÓ DEPOIS de publicada a Edge Function partner-weekly-report.
SELECT cron.unschedule('partner-weekly-report')
 WHERE EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'partner-weekly-report');
SELECT cron.schedule('partner-weekly-report', '0 8,9 * * 1', $cron$
  SELECT net.http_post(
    url := (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'project_url')
           || '/functions/v1/partner-weekly-report',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'service_role_key'),
      'Content-Type', 'application/json'),
    body := jsonb_build_object('cron', true),
    timeout_milliseconds := 60000);
$cron$);
