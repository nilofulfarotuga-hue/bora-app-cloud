-- Aplicada em produção a 2026-12-05; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261205_cartao_fidelidade_loja.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- Cartão de fidelidade da loja (opcional para cada parceiro) — missão
-- parceiros-fidelidade-relatorio-2026-12-05, BLOCO B1 (servidor) + B3 (painel admin).
-- Ordem do Danilo (05/12/2026 08:29 e 08:47): "cartão fidelidade é uma boa… tem que ter um
-- botão para eles, acionando o botão aparece para os clientes".
--
-- Padrão de carimbos (Starbucks / iFood / Glovo): à N.ª compra entregue (5 a 10) o cliente
-- ganha a oferta que a loja escolheu: um prato à escolha até Y € OU Z % de desconto.
--
-- DESLIGADO POR DEFEITO: sem linha em cartao_fidelidade_regras (ou ligado=false) nada muda
-- na loja. Um carimbo por pedido ENTREGUE do cliente na loja parceira (nunca pedido de
-- teste, nunca cancelado, nunca pedido que a própria loja chamou para um cliente de balcão).
--
-- NÃO MEXE EM DINHEIRO: o prémio fica registado como "ganho" e a loja vê no pedido seguinte
-- "Cliente com prémio do cartão: oferecer X" e dá-o à mão. Aplicar o prémio no total cobrado
-- e descontá-lo no acerto da loja (BLOCO B4) mexe em dinheiro: vive à parte, em
-- PROPOSTA_20261205_cartao_fidelidade_b4_pagamento.sql (AUTORIZO do Danilo 05/12/2026 09:18,
-- e2e_log 22999), que liga platform_settings.cartao_fidelidade_desconto_no_pagamento.
-- Só com este ficheiro aplicado (interruptor a false) a loja dá o prémio à mão.
--
-- O gatilho em orders é AFTER UPDATE OF status, só escreve nas tabelas do cartão, nunca em
-- orders, e engole qualquer erro (RAISE WARNING): nunca pode travar a entrega de um pedido.
-- =============================================================================

-- 1. Tabelas ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.cartao_fidelidade_regras (
  restaurant_id        text PRIMARY KEY REFERENCES public.restaurants(id) ON DELETE CASCADE,
  ligado               boolean NOT NULL DEFAULT false,
  compras_necessarias  int NOT NULL DEFAULT 6 CHECK (compras_necessarias BETWEEN 5 AND 10),
  premio_tipo          text NOT NULL DEFAULT 'prato_ate' CHECK (premio_tipo IN ('prato_ate', 'desconto_pct')),
  premio_valor_cents   int CHECK (premio_valor_cents BETWEEN 100 AND 5000),
  premio_pct           int CHECK (premio_pct BETWEEN 5 AND 50),
  ligado_em            timestamptz,
  desligado_em         timestamptz,
  atualizado_em        timestamptz NOT NULL DEFAULT now(),
  atualizado_por       uuid,
  CONSTRAINT cartao_fidelidade_premio_coerente CHECK (
    (premio_tipo = 'prato_ate' AND premio_valor_cents IS NOT NULL)
    OR (premio_tipo = 'desconto_pct' AND premio_pct IS NOT NULL))
);

CREATE TABLE IF NOT EXISTS public.cartao_fidelidade_premios (
  id                     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id          text NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  user_id                uuid NOT NULL,
  -- ganho = à espera; oferecido = a loja deu-o à mão (B4 desligado);
  -- usado = descontado no pagamento de um pedido (B4); anulado = cancelado pelo admin.
  estado                 text NOT NULL DEFAULT 'ganho' CHECK (estado IN ('ganho', 'oferecido', 'usado', 'anulado')),
  regra                  jsonb NOT NULL,
  premio_texto           text NOT NULL,
  ganho_em               timestamptz NOT NULL DEFAULT now(),
  ganho_com_order_id     text,
  oferecido_em           timestamptz,
  oferecido_no_order_id  text,
  oferecido_por          uuid,
  -- B4: o pedido em que o prémio foi descontado e quanto (a loja paga-o no acerto).
  usado_no_order_id      text,
  usado_em               timestamptz,
  desconto_cents         integer CHECK (desconto_cents IS NULL OR desconto_cents >= 0)
);
-- Um prémio por pedido e um pedido por prémio: nunca se usa duas vezes.
CREATE UNIQUE INDEX IF NOT EXISTS cartao_fidelidade_premios_um_por_pedido
  ON public.cartao_fidelidade_premios (usado_no_order_id) WHERE usado_no_order_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS cartao_fidelidade_premios_cliente
  ON public.cartao_fidelidade_premios (restaurant_id, user_id, estado);

CREATE TABLE IF NOT EXISTS public.cartao_fidelidade_carimbos (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  restaurant_id  text NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  user_id        uuid NOT NULL,
  order_id       text NOT NULL UNIQUE,
  premio_id      uuid REFERENCES public.cartao_fidelidade_premios(id) ON DELETE SET NULL,
  created_at     timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS cartao_fidelidade_carimbos_abertos
  ON public.cartao_fidelidade_carimbos (restaurant_id, user_id) WHERE premio_id IS NULL;

-- B4: nasce desligado aqui; o ficheiro do B4 (autorizado) liga-o.
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('cartao_fidelidade_desconto_no_pagamento', 'false'::jsonb,
        'Cartão de fidelidade: aplicar o prémio no total cobrado e descontá-lo no acerto da loja. MEXE EM DINHEIRO — só liga com AUTORIZO do Danilo. Desligado: a loja dá o prémio à mão.',
        'parceiros')
ON CONFLICT (key) DO NOTHING;

-- 2. RLS: ler só o que é seu; escrever só pelas funções abaixo ------------------
ALTER TABLE public.cartao_fidelidade_regras   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cartao_fidelidade_premios  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cartao_fidelidade_carimbos ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.cartao_fidelidade_regras, public.cartao_fidelidade_premios,
              public.cartao_fidelidade_carimbos FROM anon;
GRANT SELECT ON public.cartao_fidelidade_regras, public.cartao_fidelidade_premios,
                public.cartao_fidelidade_carimbos TO authenticated;

DROP POLICY IF EXISTS cartao_regras_le ON public.cartao_fidelidade_regras;
CREATE POLICY cartao_regras_le ON public.cartao_fidelidade_regras FOR SELECT TO authenticated
  USING (public.is_admin()
         OR EXISTS (SELECT 1 FROM public.restaurants r
                     WHERE r.id = restaurant_id AND COALESCE(r.user_id, r.user_) = auth.uid()));

DROP POLICY IF EXISTS cartao_premios_le ON public.cartao_fidelidade_premios;
CREATE POLICY cartao_premios_le ON public.cartao_fidelidade_premios FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_admin()
         OR EXISTS (SELECT 1 FROM public.restaurants r
                     WHERE r.id = restaurant_id AND COALESCE(r.user_id, r.user_) = auth.uid()));

DROP POLICY IF EXISTS cartao_carimbos_le ON public.cartao_fidelidade_carimbos;
CREATE POLICY cartao_carimbos_le ON public.cartao_fidelidade_carimbos FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_admin()
         OR EXISTS (SELECT 1 FROM public.restaurants r
                     WHERE r.id = restaurant_id AND COALESCE(r.user_id, r.user_) = auth.uid()));

-- 3. Ajudantes -----------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._cartao_fidelidade_premio_texto(p_tipo text, p_valor_cents int, p_pct int)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT CASE WHEN p_tipo = 'desconto_pct'
              THEN COALESCE(p_pct, 0)::text || ' % de desconto'
              ELSE 'um prato à escolha até ' || replace(to_char(COALESCE(p_valor_cents, 0) / 100.0, 'FM990.00'), '.', ',') || ' €'
         END;
$function$;

CREATE OR REPLACE FUNCTION public._cartao_fidelidade_e_dono(p_restaurant_id text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT auth.uid() IS NOT NULL AND (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.restaurants r
                WHERE r.id = p_restaurant_id AND COALESCE(r.user_id, r.user_) = auth.uid()));
$function$;
REVOKE ALL ON FUNCTION public._cartao_fidelidade_e_dono(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._cartao_fidelidade_e_dono(text) TO authenticated;

-- 4. O carimbo: um por pedido ENTREGUE --------------------------------------------
CREATE OR REPLACE FUNCTION public._cartao_fidelidade_carimbar()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_regra   public.cartao_fidelidade_regras%ROWTYPE;
  v_n       int;
  v_premio  uuid;
  v_ins     int;
BEGIN
  IF NEW.status IS DISTINCT FROM 'delivered' OR OLD.status IS NOT DISTINCT FROM 'delivered' THEN
    RETURN NEW;
  END IF;
  IF COALESCE(NEW.is_test_order, false) OR NEW.user_id IS NULL OR NEW.restaurant_id IS NULL
     OR NOT COALESCE(NEW.is_partner_store, false)
     OR public.pedido_parceiro_chamou(NEW.is_partner_store, NEW.order_type, NEW.user_id) THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_regra FROM public.cartao_fidelidade_regras
   WHERE restaurant_id = NEW.restaurant_id AND ligado;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.cartao_fidelidade_carimbos (restaurant_id, user_id, order_id)
  VALUES (NEW.restaurant_id, NEW.user_id, NEW.id)
  ON CONFLICT (order_id) DO NOTHING;
  GET DIAGNOSTICS v_ins = ROW_COUNT;
  IF v_ins = 0 THEN
    RETURN NEW;
  END IF;

  SELECT COUNT(*) INTO v_n FROM public.cartao_fidelidade_carimbos
   WHERE restaurant_id = NEW.restaurant_id AND user_id = NEW.user_id AND premio_id IS NULL;

  IF v_n >= v_regra.compras_necessarias THEN
    INSERT INTO public.cartao_fidelidade_premios
      (restaurant_id, user_id, regra, premio_texto, ganho_com_order_id)
    VALUES (NEW.restaurant_id, NEW.user_id,
            jsonb_build_object('compras_necessarias', v_regra.compras_necessarias,
                               'premio_tipo', v_regra.premio_tipo,
                               'premio_valor_cents', v_regra.premio_valor_cents,
                               'premio_pct', v_regra.premio_pct),
            public._cartao_fidelidade_premio_texto(v_regra.premio_tipo, v_regra.premio_valor_cents, v_regra.premio_pct),
            NEW.id)
    RETURNING id INTO v_premio;

    UPDATE public.cartao_fidelidade_carimbos c SET premio_id = v_premio
     WHERE c.id IN (SELECT c2.id FROM public.cartao_fidelidade_carimbos c2
                     WHERE c2.restaurant_id = NEW.restaurant_id AND c2.user_id = NEW.user_id
                       AND c2.premio_id IS NULL
                     ORDER BY c2.created_at, c2.id
                     LIMIT v_regra.compras_necessarias);
  END IF;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- O cartão nunca pode travar a entrega de um pedido.
  RAISE WARNING 'cartao_fidelidade_carimbar (pedido %): %', NEW.id, SQLERRM;
  RETURN NEW;
END;
$function$;
REVOKE ALL ON FUNCTION public._cartao_fidelidade_carimbar() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_cartao_fidelidade_carimbar ON public.orders;
CREATE TRIGGER trg_cartao_fidelidade_carimbar
  AFTER UPDATE OF status ON public.orders
  FOR EACH ROW
  WHEN (NEW.status = 'delivered' AND OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public._cartao_fidelidade_carimbar();

-- 5. Parceiro: ver e mudar o cartão da sua loja ------------------------------------
CREATE OR REPLACE FUNCTION public.cartao_fidelidade_da_loja(p_restaurant_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_r public.cartao_fidelidade_regras%ROWTYPE;
BEGIN
  IF NOT public._cartao_fidelidade_e_dono(p_restaurant_id) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_r FROM public.cartao_fidelidade_regras WHERE restaurant_id = p_restaurant_id;
  RETURN jsonb_build_object(
    'restaurant_id', p_restaurant_id,
    'existe', FOUND,
    'ligado', COALESCE(v_r.ligado, false),
    'compras_necessarias', COALESCE(v_r.compras_necessarias, 6),
    'premio_tipo', COALESCE(v_r.premio_tipo, 'prato_ate'),
    'premio_valor_cents', COALESCE(v_r.premio_valor_cents, 1000),
    'premio_pct', COALESCE(v_r.premio_pct, 10),
    'clientes_com_carimbos', (SELECT COUNT(DISTINCT c.user_id) FROM public.cartao_fidelidade_carimbos c
                               WHERE c.restaurant_id = p_restaurant_id),
    'carimbos', (SELECT COUNT(*) FROM public.cartao_fidelidade_carimbos c WHERE c.restaurant_id = p_restaurant_id),
    'premios_ganhos', (SELECT COUNT(*) FROM public.cartao_fidelidade_premios p
                        WHERE p.restaurant_id = p_restaurant_id AND p.estado = 'ganho'),
    'premios_oferecidos', (SELECT COUNT(*) FROM public.cartao_fidelidade_premios p
                            WHERE p.restaurant_id = p_restaurant_id AND p.estado IN ('oferecido', 'usado')));
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_da_loja(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_da_loja(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cartao_fidelidade_guardar(
  p_restaurant_id      text,
  p_ligado             boolean,
  p_compras            int DEFAULT 6,
  p_premio_tipo        text DEFAULT 'prato_ate',
  p_premio_valor_cents int DEFAULT 1000,
  p_premio_pct         int DEFAULT 10
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_antes  public.cartao_fidelidade_regras%ROWTYPE;
  v_tipo   text := CASE WHEN p_premio_tipo = 'desconto_pct' THEN 'desconto_pct' ELSE 'prato_ate' END;
  v_compras int := COALESCE(p_compras, 6);
BEGIN
  IF NOT public._cartao_fidelidade_e_dono(p_restaurant_id) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = p_restaurant_id AND COALESCE(r.is_partner, false)) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'so_lojas_parceiras');
  END IF;
  IF v_compras NOT BETWEEN 5 AND 10 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'compras_entre_5_e_10');
  END IF;
  IF v_tipo = 'prato_ate' AND COALESCE(p_premio_valor_cents, 0) NOT BETWEEN 100 AND 5000 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'valor_entre_1_e_50_euros');
  END IF;
  IF v_tipo = 'desconto_pct' AND COALESCE(p_premio_pct, 0) NOT BETWEEN 5 AND 50 THEN
    RETURN jsonb_build_object('ok', false, 'error', 'desconto_entre_5_e_50');
  END IF;

  SELECT * INTO v_antes FROM public.cartao_fidelidade_regras WHERE restaurant_id = p_restaurant_id;

  INSERT INTO public.cartao_fidelidade_regras AS c
    (restaurant_id, ligado, compras_necessarias, premio_tipo, premio_valor_cents, premio_pct,
     ligado_em, desligado_em, atualizado_em, atualizado_por)
  VALUES (p_restaurant_id, COALESCE(p_ligado, false), v_compras, v_tipo,
          CASE WHEN v_tipo = 'prato_ate' THEN p_premio_valor_cents END,
          CASE WHEN v_tipo = 'desconto_pct' THEN p_premio_pct END,
          CASE WHEN COALESCE(p_ligado, false) THEN now() END,
          CASE WHEN NOT COALESCE(p_ligado, false) THEN now() END,
          now(), auth.uid())
  ON CONFLICT (restaurant_id) DO UPDATE SET
    ligado = EXCLUDED.ligado,
    compras_necessarias = EXCLUDED.compras_necessarias,
    premio_tipo = EXCLUDED.premio_tipo,
    premio_valor_cents = EXCLUDED.premio_valor_cents,
    premio_pct = EXCLUDED.premio_pct,
    ligado_em = CASE WHEN EXCLUDED.ligado AND NOT c.ligado THEN now() ELSE c.ligado_em END,
    desligado_em = CASE WHEN NOT EXCLUDED.ligado AND c.ligado THEN now() ELSE c.desligado_em END,
    atualizado_em = now(),
    atualizado_por = auth.uid();

  IF public.is_admin() THEN
    INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
    VALUES (auth.uid(), 'cartao_fidelidade_guardar', 'restaurant', p_restaurant_id,
            jsonb_build_object('antes', to_jsonb(v_antes),
                               'depois', (SELECT to_jsonb(c2) FROM public.cartao_fidelidade_regras c2
                                           WHERE c2.restaurant_id = p_restaurant_id)));
  END IF;

  RETURN jsonb_build_object('ok', true) || public.cartao_fidelidade_da_loja(p_restaurant_id);
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_guardar(text, boolean, int, text, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_guardar(text, boolean, int, text, int, int) TO authenticated;

-- 6. Cliente: "Faltam N compras para o teu prémio" --------------------------------
-- B4 ligado = o prémio desconta sozinho no próximo pedido; desligado = a loja dá-o à mão.
CREATE OR REPLACE FUNCTION public._cartao_fidelidade_desconto_ligado()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT COALESCE((SELECT (value::text) IN ('true', '"true"') FROM public.platform_settings
                    WHERE key = 'cartao_fidelidade_desconto_no_pagamento'), false);
$function$;
REVOKE ALL ON FUNCTION public._cartao_fidelidade_desconto_ligado() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._cartao_fidelidade_desconto_ligado() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cartao_fidelidade_progresso(p_restaurant_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_r   public.cartao_fidelidade_regras%ROWTYPE;
  v_n   int := 0;
  v_premios int := 0;
BEGIN
  SELECT * INTO v_r FROM public.cartao_fidelidade_regras WHERE restaurant_id = p_restaurant_id AND ligado;
  IF NOT FOUND OR v_uid IS NULL THEN
    RETURN jsonb_build_object('ativo', false);
  END IF;
  SELECT COUNT(*) INTO v_n FROM public.cartao_fidelidade_carimbos
   WHERE restaurant_id = p_restaurant_id AND user_id = v_uid AND premio_id IS NULL;
  SELECT COUNT(*) INTO v_premios FROM public.cartao_fidelidade_premios
   WHERE restaurant_id = p_restaurant_id AND user_id = v_uid AND estado = 'ganho';
  RETURN jsonb_build_object(
    'ativo', true,
    'compras_necessarias', v_r.compras_necessarias,
    'carimbos', v_n,
    'faltam', GREATEST(v_r.compras_necessarias - v_n, 0),
    'premio_tipo', v_r.premio_tipo,
    'premio_valor_cents', v_r.premio_valor_cents,
    'premio_pct', v_r.premio_pct,
    'premios_por_usar', v_premios,
    'desconto_automatico', public._cartao_fidelidade_desconto_ligado());
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_progresso(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_progresso(text) TO authenticated;

-- 7. Loja: prémio do cliente deste pedido + "já ofereci" ---------------------------
CREATE OR REPLACE FUNCTION public.cartao_fidelidade_premio_do_pedido(p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_o record;
  v_p public.cartao_fidelidade_premios%ROWTYPE;
BEGIN
  SELECT o.id, o.restaurant_id, o.user_id INTO v_o FROM public.orders o WHERE o.id = p_order_id;
  IF NOT FOUND OR v_o.user_id IS NULL THEN
    RETURN jsonb_build_object('tem_premio', false);
  END IF;
  -- A loja dona e o próprio cliente do pedido podem ver.
  IF NOT public._cartao_fidelidade_e_dono(v_o.restaurant_id) AND v_o.user_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  -- 1.º o prémio já ligado a ESTE pedido (descontado no pagamento ou oferecido à mão);
  -- senão, com o B4 desligado, um prémio ganho à espera (a loja oferece-o à mão).
  -- Com o B4 ligado um prémio à espera desconta sozinho no próximo pedido: não se pede à loja.
  SELECT * INTO v_p FROM public.cartao_fidelidade_premios p
   WHERE p.restaurant_id = v_o.restaurant_id AND p.user_id = v_o.user_id
     AND (p.usado_no_order_id = p_order_id OR p.oferecido_no_order_id = p_order_id
          OR (p.estado = 'ganho' AND NOT public._cartao_fidelidade_desconto_ligado()))
     AND COALESCE(p.ganho_com_order_id, '') <> p_order_id
   ORDER BY (COALESCE(p.usado_no_order_id, p.oferecido_no_order_id) = p_order_id) DESC NULLS LAST, p.ganho_em
   LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('tem_premio', false);
  END IF;
  RETURN jsonb_build_object(
    'tem_premio', true, 'premio_id', v_p.id, 'estado', v_p.estado,
    'premio_tipo', v_p.regra->>'premio_tipo',
    'premio_valor_cents', (v_p.regra->>'premio_valor_cents')::int,
    'premio_pct', (v_p.regra->>'premio_pct')::int,
    'premio_texto', v_p.premio_texto,
    'desconto_cents', v_p.desconto_cents);
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_premio_do_pedido(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_premio_do_pedido(text) TO authenticated;

CREATE OR REPLACE FUNCTION public.cartao_fidelidade_marcar_oferecido(p_premio_id uuid, p_order_id text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_p public.cartao_fidelidade_premios%ROWTYPE;
BEGIN
  SELECT * INTO v_p FROM public.cartao_fidelidade_premios WHERE id = p_premio_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'error', 'premio_inexistente');
  END IF;
  IF NOT public._cartao_fidelidade_e_dono(v_p.restaurant_id) THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.orders o
                  WHERE o.id = p_order_id AND o.restaurant_id = v_p.restaurant_id AND o.user_id = v_p.user_id) THEN
    RETURN jsonb_build_object('ok', false, 'error', 'pedido_nao_e_deste_cliente');
  END IF;
  IF v_p.estado <> 'ganho' THEN
    RETURN jsonb_build_object('ok', v_p.oferecido_no_order_id = p_order_id, 'estado', v_p.estado);
  END IF;
  UPDATE public.cartao_fidelidade_premios
     SET estado = 'oferecido', oferecido_em = now(), oferecido_no_order_id = p_order_id, oferecido_por = auth.uid()
   WHERE id = p_premio_id;
  RETURN jsonb_build_object('ok', true, 'estado', 'oferecido');
END;
$function$;
REVOKE ALL ON FUNCTION public.cartao_fidelidade_marcar_oferecido(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cartao_fidelidade_marcar_oferecido(uuid, text) TO authenticated;

-- 8. Painel admin (PT-BR) --------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_cartao_fidelidade_lojas()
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
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
             'restaurant_id', r.id, 'nome', r.name,
             'ligado', COALESCE(c.ligado, false),
             'tem_regra', c.restaurant_id IS NOT NULL,
             'compras_necessarias', COALESCE(c.compras_necessarias, 6),
             'premio_tipo', COALESCE(c.premio_tipo, 'prato_ate'),
             'premio_valor_cents', COALESCE(c.premio_valor_cents, 1000),
             'premio_pct', COALESCE(c.premio_pct, 10),
             'ligado_em', c.ligado_em,
             'clientes', (SELECT COUNT(DISTINCT k.user_id) FROM public.cartao_fidelidade_carimbos k WHERE k.restaurant_id = r.id),
             'carimbos', (SELECT COUNT(*) FROM public.cartao_fidelidade_carimbos k WHERE k.restaurant_id = r.id),
             'premios_ganhos', (SELECT COUNT(*) FROM public.cartao_fidelidade_premios p WHERE p.restaurant_id = r.id AND p.estado = 'ganho'),
             'premios_oferecidos', (SELECT COUNT(*) FROM public.cartao_fidelidade_premios p WHERE p.restaurant_id = r.id AND p.estado IN ('oferecido', 'usado')))
           ORDER BY COALESCE(c.ligado, false) DESC, r.name)
      FROM public.restaurants r
      LEFT JOIN public.cartao_fidelidade_regras c ON c.restaurant_id = r.id
     WHERE COALESCE(r.is_partner, false) AND r.approval_status = 'approved'), '[]'::jsonb);
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_cartao_fidelidade_lojas() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cartao_fidelidade_lojas() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_cartao_fidelidade_premios(p_restaurant_id text)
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
    'clientes', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'user_id', x.user_id,
               'cliente', COALESCE(NULLIF(trim(COALESCE(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', '')), ''), u.email),
               'carimbos_abertos', x.abertos, 'carimbos_total', x.total, 'ultimo', x.ultimo)
             ORDER BY x.ultimo DESC)
        FROM (SELECT k.user_id, COUNT(*) FILTER (WHERE k.premio_id IS NULL) AS abertos,
                     COUNT(*) AS total, MAX(k.created_at) AS ultimo
                FROM public.cartao_fidelidade_carimbos k
               WHERE k.restaurant_id = p_restaurant_id GROUP BY k.user_id) x
        LEFT JOIN auth.users u ON u.id = x.user_id), '[]'::jsonb),
    'premios', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
               'id', p.id, 'estado', p.estado, 'premio_texto', p.premio_texto,
               'cliente', COALESCE(NULLIF(trim(COALESCE(u.raw_user_meta_data->>'full_name', u.raw_user_meta_data->>'name', '')), ''), u.email),
               'ganho_em', p.ganho_em, 'oferecido_em', p.oferecido_em,
               'oferecido_no_order_id', p.oferecido_no_order_id,
               'usado_no_order_id', p.usado_no_order_id, 'usado_em', p.usado_em, 'desconto_cents', p.desconto_cents)
             ORDER BY p.ganho_em DESC)
        FROM public.cartao_fidelidade_premios p
        LEFT JOIN auth.users u ON u.id = p.user_id
       WHERE p.restaurant_id = p_restaurant_id), '[]'::jsonb));
END;
$function$;
REVOKE ALL ON FUNCTION public.admin_cartao_fidelidade_premios(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cartao_fidelidade_premios(text) TO authenticated;
