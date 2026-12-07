-- Aplicada em produção a 2026-12-07; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b32_parte1_bora_mais.sql (igual ao de produção ignorando comentários e espaços).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B32, 06/12/2026 — PARTE 1 de 2
-- BORA+ : assinatura de 4,99 €/mês ou 49,99 €/ano (IVA incluído) que dá ENTREGA GRÁTIS
-- (só a taxa base dos primeiros 4 km; os km a mais e o suplemento de apartamento pagam-se)
-- em pedidos de restaurantes, mercados e lojas a partir de 15 €.
--
-- ISTO MEXE EM PAGAMENTO/DINHEIRO (assinatura cobrada pela Stripe). Autorização do Danilo:
-- 05/12/2026 10:02 ("Eu autorizo fazer o que mexe com o dinheiro aí"), valores do prompt
-- nota-90 B32. Esta PARTE 1 SÓ CRIA coisas novas: sozinha não muda o preço de nenhum pedido
-- (quem tira a taxa é a PARTE 2) e o interruptor nasce DESLIGADO.
--
-- Sem DROP, sem ALTER FUNCTION, sem mudar assinaturas. REVOKE só sobre as funções NOVAS deste
-- ficheiro (no Supabase as funções novas nascem abertas a anon/authenticated).
--
-- O que cria:
--   1. platform_settings: feature_bora_mais = false; bora_mais_config (preços, mínimo, tipos de
--      pedido, primeiro mês grátis DESLIGADO, IVA 23 %, endereço de regresso do pagamento).
--   2. bora_mais_assinaturas  — uma linha por assinatura (estado, plano, período, Stripe).
--      bora_mais_pagamentos   — uma linha por fatura paga na Stripe (stripe_invoice_id ÚNICO =
--                               chave de idempotência: a mesma fatura nunca conta 2 vezes).
--      bora_mais_beneficios   — uma linha por pedido com entrega grátis (order_id ÚNICO).
--      RLS: o cliente só LÊ as suas linhas; ninguém escreve pela app (só as funções abaixo).
--   3. bora_mais_desconto_entrega(...) — quanto sai da taxa de entrega (0 se desligado, sem
--      assinatura viva, abaixo do mínimo, tipo de pedido fora). A PARTE 2 chama-a no
--      quote_order_pricing e no _create_order_core, no mesmo sítio da "entrega grátis no
--      1.º pedido". O estafeta recebe o mesmo: o desconto sai da comissão da Bora.
--   4. Funções da Edge Function bora-mais (só service_role): iniciar, sincronizar com a Stripe,
--      marcar cancelamento.
--   5. bora_mais_estado() para a app (Perfil > Bora+).
--   6. Painel admin PT-BR: admin_bora_mais_resumo, admin_bora_mais_lista (exportar CSV),
--      admin_bora_mais_configurar (ligar/desligar e valores), auditado em admin_audit_log.
--
-- REVERTER (em comentário, não se corre): desligar feature_bora_mais no painel chega para
-- nenhum pedido ter desconto. Os objetos novos podem ficar (vazios não fazem nada).
-- =============================================================================

-- 1. Definições ---------------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_bora_mais', 'false'::jsonb,
        'nota-90 B32: Bora+ (assinatura com entrega grátis). Desligado = ninguém assina e nenhum pedido tem desconto.',
        'features')
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('bora_mais_config',
        jsonb_build_object(
          'preco_mensal_cents', 499,
          'preco_anual_cents', 4999,
          'pedido_minimo_cents', 1500,
          'tipos', jsonb_build_array('restaurant', 'storeShopping'),
          'primeiro_mes_gratis', false,
          'dias_gratis', 30,
          'iva_pct', 23,
          'url_regresso', 'https://boraguarda.com/bora-mais'),
        'nota-90 B32: valores do Bora+. Preços com IVA incluído. Mudar só pelo painel (Dinheiro > Bora+).',
        'pricing')
ON CONFLICT (key) DO NOTHING;

-- 2. Tabelas -------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.bora_mais_assinaturas (
  id                         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id                    uuid NOT NULL,
  plano                      text NOT NULL CHECK (plano IN ('mensal', 'anual')),
  preco_cents                integer NOT NULL CHECK (preco_cents > 0),
  estado                     text NOT NULL DEFAULT 'por_pagar'
                             CHECK (estado IN ('por_pagar', 'em_teste', 'ativa', 'a_terminar',
                                               'terminada', 'falhou', 'anulada')),
  inicio_em                  timestamptz,
  fim_periodo                timestamptz,
  cancelar_no_fim            boolean NOT NULL DEFAULT false,
  cancelada_em               timestamptz,
  teste                      boolean NOT NULL DEFAULT false,
  stripe_account             text,
  stripe_customer_id         text,
  stripe_subscription_id     text UNIQUE,
  stripe_checkout_session_id text UNIQUE,
  criada_em                  timestamptz NOT NULL DEFAULT now(),
  atualizada_em              timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.bora_mais_assinaturas IS
  'nota-90 B32 Bora+: uma linha por assinatura. Só as funções bora_mais_* escrevem.';
-- No máximo UMA assinatura viva (ou por pagar) por pessoa.
CREATE UNIQUE INDEX IF NOT EXISTS bora_mais_assinaturas_uma_viva
  ON public.bora_mais_assinaturas (user_id)
  WHERE estado IN ('por_pagar', 'em_teste', 'ativa', 'a_terminar');
CREATE INDEX IF NOT EXISTS bora_mais_assinaturas_user ON public.bora_mais_assinaturas (user_id, criada_em DESC);

CREATE TABLE IF NOT EXISTS public.bora_mais_pagamentos (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  assinatura_id     uuid NOT NULL REFERENCES public.bora_mais_assinaturas(id),
  user_id           uuid NOT NULL,
  stripe_invoice_id text NOT NULL UNIQUE,
  valor_cents       integer NOT NULL CHECK (valor_cents >= 0),
  iva_cents         integer NOT NULL DEFAULT 0,
  -- Revisão 07/12: devolvido ao cliente na Stripe (reembolso + disputa perdida). Abate à receita.
  reembolsado_cents integer NOT NULL DEFAULT 0 CHECK (reembolsado_cents >= 0),
  periodo_inicio    timestamptz,
  periodo_fim       timestamptz,
  pago_em           timestamptz NOT NULL DEFAULT now(),
  teste             boolean NOT NULL DEFAULT false
);
COMMENT ON TABLE public.bora_mais_pagamentos IS
  'nota-90 B32 Bora+: faturas pagas na Stripe. stripe_invoice_id único = a mesma fatura nunca conta duas vezes.';
CREATE INDEX IF NOT EXISTS bora_mais_pagamentos_pago_em ON public.bora_mais_pagamentos (pago_em);
ALTER TABLE public.bora_mais_pagamentos
  ADD COLUMN IF NOT EXISTS reembolsado_cents integer NOT NULL DEFAULT 0 CHECK (reembolsado_cents >= 0);

CREATE TABLE IF NOT EXISTS public.bora_mais_beneficios (
  order_id       text PRIMARY KEY,
  user_id        uuid NOT NULL,
  assinatura_id  uuid REFERENCES public.bora_mais_assinaturas(id),
  desconto       numeric(10,2) NOT NULL CHECK (desconto > 0),
  taxa_paga      numeric(10,2),
  subtotal       numeric(10,2),
  teste          boolean NOT NULL DEFAULT false,
  criado_em      timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.bora_mais_beneficios IS
  'nota-90 B32 Bora+: um pedido com entrega grátis = uma linha (o custo para a Bora). Escrita pelo gatilho da PARTE 2.';
CREATE INDEX IF NOT EXISTS bora_mais_beneficios_criado ON public.bora_mais_beneficios (criado_em);
CREATE INDEX IF NOT EXISTS bora_mais_beneficios_user ON public.bora_mais_beneficios (user_id);

ALTER TABLE public.bora_mais_assinaturas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bora_mais_pagamentos  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.bora_mais_beneficios  ENABLE ROW LEVEL SECURITY;

DO $pol$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'bora_mais_assinaturas' AND policyname = 'bora_mais_assinaturas_ler_minhas') THEN
    CREATE POLICY bora_mais_assinaturas_ler_minhas ON public.bora_mais_assinaturas
      FOR SELECT TO authenticated USING (user_id = auth.uid());
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'bora_mais_pagamentos' AND policyname = 'bora_mais_pagamentos_ler_meus') THEN
    CREATE POLICY bora_mais_pagamentos_ler_meus ON public.bora_mais_pagamentos
      FOR SELECT TO authenticated USING (user_id = auth.uid());
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE schemaname = 'public'
                  AND tablename = 'bora_mais_beneficios' AND policyname = 'bora_mais_beneficios_ler_meus') THEN
    CREATE POLICY bora_mais_beneficios_ler_meus ON public.bora_mais_beneficios
      FOR SELECT TO authenticated USING (user_id = auth.uid());
  END IF;
END
$pol$;

-- 3. Valores e regra do desconto ----------------------------------------------
CREATE OR REPLACE FUNCTION public.bora_mais_config()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  -- Valores de fábrica por baixo do que estiver gravado (uma chave em falta nunca dá NULL).
  SELECT jsonb_build_object(
           'preco_mensal_cents', 499, 'preco_anual_cents', 4999, 'pedido_minimo_cents', 1500,
           'tipos', jsonb_build_array('restaurant', 'storeShopping'),
           'primeiro_mes_gratis', false, 'dias_gratis', 30, 'iva_pct', 23,
           'url_regresso', 'https://boraguarda.com/bora-mais')
         || COALESCE((SELECT value FROM public.platform_settings
                       WHERE key = 'bora_mais_config' AND jsonb_typeof(value) = 'object'), '{}'::jsonb)
$fn$;

CREATE OR REPLACE FUNCTION public.bora_mais_ligado()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT COALESCE((SELECT lower(trim(both '"' from value::text)) = 'true'
                     FROM public.platform_settings WHERE key = 'feature_bora_mais'), false)
$fn$;

-- A assinatura que dá direito HOJE: em teste, ativa ou a terminar (cancelada mas ainda no
-- período pago). NULL se não houver.
CREATE OR REPLACE FUNCTION public.bora_mais_assinatura_viva(p_user uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT a.id FROM public.bora_mais_assinaturas a
   WHERE a.user_id = p_user
     AND a.estado IN ('em_teste', 'ativa', 'a_terminar')
     AND a.fim_periodo > now()
   ORDER BY a.fim_periodo DESC
   LIMIT 1
$fn$;

-- Quanto sai da taxa de entrega com o Bora+.
--   p_fee      = a taxa de entrega que o pedido ainda tem (já depois da entrega grátis da loja
--                e da do 1.º pedido: assim nunca se tira a mesma taxa base duas vezes);
--   desconto   = a parte da TAXA BASE que ainda lá está = p_fee − km a mais − apartamento,
--                no máximo delivery_base_fee_cents (2,50 €). Os km a mais e o apartamento
--                usam as MESMAS definições e o mesmo arredondamento do pricing_calculate.
--   p_marcar   = TRUE só no _create_order_core: deixa a marca da transação que o gatilho
--                orders_zz_bora_mais_beneficio usa para escrever a linha em bora_mais_beneficios.
CREATE OR REPLACE FUNCTION public.bora_mais_desconto_entrega(
  p_user uuid, p_fee numeric, p_subtotal numeric, p_distance_km numeric,
  p_service_type text, p_apartment boolean, p_marcar boolean DEFAULT false)
RETURNS numeric
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_cfg    jsonb;
  v_ass    uuid;
  v_s      jsonb;
  v_base   numeric;
  v_extra  numeric;
  v_apt    numeric := 0;
  v_desc   numeric;
BEGIN
  IF p_user IS NULL OR COALESCE(p_fee, 0) <= 0 THEN RETURN 0; END IF;
  IF NOT public.bora_mais_ligado() THEN RETURN 0; END IF;
  v_cfg := public.bora_mais_config();
  IF NOT (v_cfg->'tipos') ? COALESCE(p_service_type, '') THEN RETURN 0; END IF;
  IF ROUND(COALESCE(p_subtotal, 0) * 100) < COALESCE((v_cfg->>'pedido_minimo_cents')::int, 1500) THEN
    RETURN 0;
  END IF;
  v_ass := public.bora_mais_assinatura_viva(p_user);
  IF v_ass IS NULL THEN RETURN 0; END IF;

  SELECT jsonb_object_agg(key, value) INTO v_s FROM public.platform_settings
   WHERE key IN ('delivery_base_fee_cents', 'delivery_base_distance_km', 'delivery_per_km_cents',
                 'apartment_surcharge_total_cents');
  v_base  := COALESCE((v_s->>'delivery_base_fee_cents')::numeric, 250) / 100.0;
  v_extra := ROUND(GREATEST(0, GREATEST(1.0, COALESCE(p_distance_km, 1.0))
                               - COALESCE((v_s->>'delivery_base_distance_km')::numeric, 4))
                   * COALESCE((v_s->>'delivery_per_km_cents')::numeric, 50) / 100.0, 2);
  IF COALESCE(p_apartment, false) THEN
    v_apt := COALESCE((v_s->>'apartment_surcharge_total_cents')::numeric, 0) / 100.0;
  END IF;
  v_desc := ROUND(GREATEST(0, LEAST(v_base, p_fee - v_extra - v_apt)), 2);

  IF p_marcar AND v_desc > 0 THEN
    PERFORM set_config('bora.mais_desconto', v_desc::text || '|' || p_user::text || '|' || v_ass::text, true);
  END IF;
  RETURN v_desc;
END
$fn$;

-- Gatilho (criado na PARTE 2): escreve a linha do benefício quando o _create_order_core
-- deixou a marca. Nunca faz falhar o pedido: um erro aqui só dá um aviso no registo.
CREATE OR REPLACE FUNCTION public.bora_mais_registar_beneficio()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_marca text := NULLIF(current_setting('bora.mais_desconto', true), '');
  v_p     text[];
BEGIN
  IF v_marca IS NULL THEN RETURN NULL; END IF;
  PERFORM set_config('bora.mais_desconto', '', true);  -- a marca serve a UM pedido
  BEGIN
    v_p := string_to_array(v_marca, '|');
    IF NEW.user_id IS NOT NULL AND NEW.user_id::text = v_p[2] THEN
      INSERT INTO public.bora_mais_beneficios (order_id, user_id, assinatura_id, desconto, taxa_paga, subtotal, teste)
      VALUES (NEW.id::text, v_p[2]::uuid, NULLIF(v_p[3], '')::uuid, v_p[1]::numeric,
              NEW.delivery_fee, NEW.subtotal, COALESCE(NEW.is_test_order, false))
      ON CONFLICT (order_id) DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'bora_mais_registar_beneficio: pedido % sem linha (%).', NEW.id, SQLERRM;
  END;
  RETURN NULL;
END
$fn$;

-- 4. Funções da Edge Function bora-mais (só service_role) --------------------
-- Cria a assinatura 'por_pagar' com o preço de HOJE (o painel pode mudar o preço; quem já
-- assinou fica com o seu).
-- Revisão 07/12 (assinatura órfã): só anula um 'por_pagar' que NUNCA chegou à Stripe (sem
-- sessão nem subscrição). Um 'por_pagar' com sessão de pagamento só se fecha depois de a Edge
-- Function ler a sessão na Stripe: paga → sincroniza; aberta → expira-a; expirada → anula
-- (bora_mais_sincronizar com status 'expired'). Enquanto houver um assim, recusa 'por_conferir':
-- nunca se abre uma segunda cobrança por cima de uma que pode já estar paga.
-- Com o último pagamento em falta ('falhou', a Stripe ainda tenta cobrar) recusa
-- 'pagamento_em_falta': o cliente atualiza o cartão ou cancela, nunca fica com duas subscrições.
CREATE OR REPLACE FUNCTION public.bora_mais_iniciar(p_user uuid, p_plano text, p_teste boolean DEFAULT false)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_cfg   jsonb := public.bora_mais_config();
  v_preco integer;
  v_id    uuid;
BEGIN
  IF p_user IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_sessao'); END IF;
  IF NOT public.bora_mais_ligado() THEN RETURN jsonb_build_object('ok', false, 'erro', 'desligado'); END IF;
  IF p_plano NOT IN ('mensal', 'anual') THEN RETURN jsonb_build_object('ok', false, 'erro', 'plano_invalido'); END IF;
  -- Cancelada e com o período pago já acabado: terminou (a Edge Function sincroniza com a
  -- Stripe antes de chamar esta, por isso uma 'ativa' vencida já vem atualizada).
  UPDATE public.bora_mais_assinaturas SET estado = 'terminada', atualizada_em = now()
   WHERE user_id = p_user AND estado = 'a_terminar' AND fim_periodo <= now();
  IF EXISTS (SELECT 1 FROM public.bora_mais_assinaturas
              WHERE user_id = p_user AND estado IN ('em_teste', 'ativa', 'a_terminar')) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'ja_assinante');
  END IF;
  IF EXISTS (SELECT 1 FROM public.bora_mais_assinaturas
              WHERE user_id = p_user AND estado = 'falhou') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'pagamento_em_falta');
  END IF;
  IF EXISTS (SELECT 1 FROM public.bora_mais_assinaturas
              WHERE user_id = p_user AND estado = 'por_pagar'
                AND (stripe_checkout_session_id IS NOT NULL OR stripe_subscription_id IS NOT NULL)) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'por_conferir');
  END IF;
  UPDATE public.bora_mais_assinaturas SET estado = 'anulada', atualizada_em = now()
   WHERE user_id = p_user AND estado = 'por_pagar'
     AND stripe_checkout_session_id IS NULL AND stripe_subscription_id IS NULL;
  v_preco := CASE p_plano WHEN 'anual' THEN (v_cfg->>'preco_anual_cents')::int
                          ELSE (v_cfg->>'preco_mensal_cents')::int END;
  INSERT INTO public.bora_mais_assinaturas (user_id, plano, preco_cents, teste)
  VALUES (p_user, p_plano, v_preco, COALESCE(p_teste, false))
  RETURNING id INTO v_id;
  RETURN jsonb_build_object(
    'ok', true, 'id', v_id, 'plano', p_plano, 'preco_cents', v_preco,
    -- O primeiro mês grátis só vale para quem nunca teve Bora+ pago ou em teste.
    'dias_gratis', CASE WHEN COALESCE((v_cfg->>'primeiro_mes_gratis')::boolean, false)
                         AND NOT EXISTS (SELECT 1 FROM public.bora_mais_assinaturas x
                                          WHERE x.user_id = p_user AND x.id <> v_id
                                            AND x.estado IN ('em_teste', 'ativa', 'a_terminar', 'terminada', 'falhou'))
                        THEN COALESCE((v_cfg->>'dias_gratis')::int, 30) ELSE 0 END,
    'url_regresso', v_cfg->>'url_regresso');
END
$fn$;

-- Copia para a base o que a Stripe diz da assinatura. Chamada depois do checkout, no
-- cancelamento e pela ronda (renovações). Aplicar o mesmo estado duas vezes = igual.
-- p_dados: { stripe_account, stripe_customer_id, stripe_subscription_id,
--            stripe_checkout_session_id, status, current_period_start, current_period_end
--            (segundos Unix), cancel_at_period_end, faturas: [{ id, valor_cents,
--            periodo_inicio, periodo_fim, pago_em }] (só as PAGAS) }
-- status 'expired' = a SESSÃO de pagamento expirou sem ser paga (lida na Stripe pela Edge
-- Function, ou expirada por ela antes de abrir outra): um 'por_pagar' passa a 'anulada'.
CREATE OR REPLACE FUNCTION public.bora_mais_sincronizar(p_assinatura uuid, p_dados jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_a      public.bora_mais_assinaturas;
  v_status text := COALESCE(p_dados->>'status', '');
  v_fim    boolean := COALESCE((p_dados->>'cancel_at_period_end')::boolean, false);
  v_estado text;
  v_iva    numeric := COALESCE((public.bora_mais_config()->>'iva_pct')::numeric, 23);
  v_f      jsonb;
  v_novas  integer := 0;
  v_n      integer;
BEGIN
  SELECT * INTO v_a FROM public.bora_mais_assinaturas WHERE id = p_assinatura FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_existe'); END IF;

  v_estado := CASE
    WHEN v_status = 'trialing' THEN CASE WHEN v_fim THEN 'a_terminar' ELSE 'em_teste' END
    WHEN v_status = 'active'   THEN CASE WHEN v_fim THEN 'a_terminar' ELSE 'ativa' END
    WHEN v_status IN ('past_due', 'unpaid') THEN 'falhou'
    WHEN v_status IN ('canceled', 'incomplete_expired', 'expired') THEN
         CASE WHEN v_a.estado = 'por_pagar' THEN 'anulada' ELSE 'terminada' END
    WHEN v_status = 'incomplete' THEN 'por_pagar'
    ELSE v_a.estado END;

  UPDATE public.bora_mais_assinaturas SET
    estado                     = v_estado,
    stripe_account             = COALESCE(p_dados->>'stripe_account', stripe_account),
    stripe_customer_id         = COALESCE(p_dados->>'stripe_customer_id', stripe_customer_id),
    stripe_subscription_id     = COALESCE(p_dados->>'stripe_subscription_id', stripe_subscription_id),
    stripe_checkout_session_id = COALESCE(p_dados->>'stripe_checkout_session_id', stripe_checkout_session_id),
    inicio_em   = COALESCE(inicio_em, to_timestamp(NULLIF(p_dados->>'current_period_start', '')::double precision)),
    fim_periodo = COALESCE(to_timestamp(NULLIF(p_dados->>'current_period_end', '')::double precision), fim_periodo),
    cancelar_no_fim = v_fim,
    cancelada_em = CASE WHEN v_fim THEN COALESCE(cancelada_em, now()) ELSE NULL END,
    atualizada_em = now()
  WHERE id = p_assinatura;

  FOR v_f IN SELECT * FROM jsonb_array_elements(COALESCE(p_dados->'faturas', '[]'::jsonb)) LOOP
    INSERT INTO public.bora_mais_pagamentos (assinatura_id, user_id, stripe_invoice_id, valor_cents, iva_cents,
                                             periodo_inicio, periodo_fim, pago_em, teste)
    VALUES (p_assinatura, v_a.user_id, v_f->>'id', (v_f->>'valor_cents')::int,
            ROUND((v_f->>'valor_cents')::numeric * v_iva / (100 + v_iva))::int,
            to_timestamp(NULLIF(v_f->>'periodo_inicio', '')::double precision),
            to_timestamp(NULLIF(v_f->>'periodo_fim', '')::double precision),
            COALESCE(to_timestamp(NULLIF(v_f->>'pago_em', '')::double precision), now()),
            v_a.teste)
    ON CONFLICT (stripe_invoice_id) DO NOTHING;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    v_novas := v_novas + v_n;
    -- Revisão 07/12: reembolso ou disputa perdida na Stripe. A fatura continua a contar uma vez;
    -- só o valor devolvido é atualizado (nunca acima do que foi pago).
    UPDATE public.bora_mais_pagamentos
       SET reembolsado_cents = LEAST(valor_cents, GREATEST(0, (v_f->>'reembolsado_cents')::int))
     WHERE stripe_invoice_id = v_f->>'id'
       AND v_f ? 'reembolsado_cents'
       AND reembolsado_cents IS DISTINCT FROM LEAST(valor_cents, GREATEST(0, (v_f->>'reembolsado_cents')::int));
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'id', p_assinatura, 'estado', v_estado,
                            'faturas_novas', v_novas,
                            'fim_periodo', (SELECT fim_periodo FROM public.bora_mais_assinaturas WHERE id = p_assinatura));
END
$fn$;

-- A assinatura de quem pede (para a Edge Function cancelar/confirmar a certa). Inclui 'falhou'
-- (a Stripe ainda tenta cobrar): o cliente tem de a conseguir cancelar.
CREATE OR REPLACE FUNCTION public.bora_mais_da_pessoa(p_user uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT to_jsonb(a) FROM public.bora_mais_assinaturas a
   WHERE a.user_id = p_user AND a.estado IN ('por_pagar', 'em_teste', 'ativa', 'a_terminar', 'falhou')
   ORDER BY a.criada_em DESC LIMIT 1
$fn$;

-- Assinaturas que a ronda tem de ir conferir à Stripe (renovação, falha, fim do período) e os
-- 'por_pagar' com sessão de pagamento (pago no navegador e a app perdeu o regresso: a ronda lê a
-- sessão, sincroniza se foi paga e anula se expirou).
CREATE OR REPLACE FUNCTION public.bora_mais_por_conferir(p_limite integer DEFAULT 200)
RETURNS SETOF public.bora_mais_assinaturas
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT * FROM public.bora_mais_assinaturas
   WHERE (stripe_subscription_id IS NOT NULL
          AND estado IN ('em_teste', 'ativa', 'a_terminar', 'falhou')
          AND (estado = 'falhou' OR fim_periodo IS NULL OR fim_periodo < now() + interval '1 day'
               OR atualizada_em < now() - interval '1 day'))
      OR (estado = 'por_pagar'
          AND (stripe_checkout_session_id IS NOT NULL OR stripe_subscription_id IS NOT NULL))
   ORDER BY fim_periodo NULLS FIRST, criada_em
   LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 200), 1000))
$fn$;

-- 5. Para a app (Perfil > Bora+) ----------------------------------------------
CREATE OR REPLACE FUNCTION public.bora_mais_estado()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_cfg jsonb := public.bora_mais_config();
  v_a   public.bora_mais_assinaturas;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  -- 'falhou' também aparece (o cliente vê que o pagamento falhou e pode cancelar).
  SELECT * INTO v_a FROM public.bora_mais_assinaturas
   WHERE user_id = v_uid
     AND ((estado IN ('em_teste', 'ativa', 'a_terminar') AND fim_periodo > now()) OR estado = 'falhou')
   ORDER BY criada_em DESC LIMIT 1;
  RETURN jsonb_build_object(
    'ligado', public.bora_mais_ligado(),
    'preco_mensal_cents', (v_cfg->>'preco_mensal_cents')::int,
    'preco_anual_cents', (v_cfg->>'preco_anual_cents')::int,
    'pedido_minimo_cents', (v_cfg->>'pedido_minimo_cents')::int,
    'primeiro_mes_gratis', COALESCE((v_cfg->>'primeiro_mes_gratis')::boolean, false)
                           AND NOT EXISTS (SELECT 1 FROM public.bora_mais_assinaturas x
                                            WHERE x.user_id = v_uid
                                              AND x.estado IN ('em_teste', 'ativa', 'a_terminar', 'terminada', 'falhou')),
    'dias_gratis', (v_cfg->>'dias_gratis')::int,
    'assinatura', CASE WHEN v_a.id IS NULL THEN NULL ELSE jsonb_build_object(
        'id', v_a.id, 'plano', v_a.plano, 'estado', v_a.estado, 'preco_cents', v_a.preco_cents,
        'fim_periodo', v_a.fim_periodo, 'cancelar_no_fim', v_a.cancelar_no_fim) END,
    -- Pagamento aberto no navegador e ainda não conferido: a app pede 'confirmar' ao abrir.
    'por_confirmar', EXISTS (SELECT 1 FROM public.bora_mais_assinaturas x
                              WHERE x.user_id = v_uid AND x.estado = 'por_pagar'
                                AND x.stripe_checkout_session_id IS NOT NULL),
    'poupado', COALESCE((SELECT SUM(desconto) FROM public.bora_mais_beneficios WHERE user_id = v_uid), 0),
    'entregas_gratis', (SELECT count(*) FROM public.bora_mais_beneficios WHERE user_id = v_uid));
END
$fn$;

-- 6. Painel admin (PT-BR) ------------------------------------------------------
-- Revisão 07/12: um pedido cancelado, rejeitado ou reembolsado não custou a entrega à Bora.
-- A linha em bora_mais_beneficios fica (histórico), mas não entra nas contas do mês.
CREATE OR REPLACE FUNCTION public.bora_mais_beneficio_conta(p_order_id text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
  SELECT NOT EXISTS (
    SELECT 1 FROM public.orders o
     WHERE o.id = p_order_id
       AND (o.status::text IN ('cancelled', 'rejected')
            OR o.payment_status::text IN ('refunded', 'cancelled', 'cancelled_no_charge', 'cancelled_with_debt')));
$fn$;

CREATE OR REPLACE FUNCTION public.admin_bora_mais_resumo(p_mes date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  -- Mês civil em Lisboa (regra do painel: hora de Lisboa em todos os contadores).
  v_ini timestamptz := (date_trunc('month', COALESCE(p_mes, (now() AT TIME ZONE 'Europe/Lisbon')::date))::timestamp)
                       AT TIME ZONE 'Europe/Lisbon';
  v_fim timestamptz := ((date_trunc('month', COALESCE(p_mes, (now() AT TIME ZONE 'Europe/Lisbon')::date)) + interval '1 month')::timestamp)
                       AT TIME ZONE 'Europe/Lisbon';
  v_receita bigint;
  v_iva     bigint;
  v_reemb   bigint;
  v_custo   numeric;
  v_n_benef bigint;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  -- Assinaturas e pedidos de teste ficam fora das contas (regra do painel limpo).
  -- Receita = pago − devolvido (reembolso/disputa), no mês em que a fatura foi paga; o IVA
  -- acompanha a parte que ficou.
  SELECT COALESCE(SUM(valor_cents - reembolsado_cents), 0),
         COALESCE(SUM(ROUND(iva_cents::numeric * (valor_cents - reembolsado_cents) / NULLIF(valor_cents, 0))), 0),
         COALESCE(SUM(reembolsado_cents), 0)
    INTO v_receita, v_iva, v_reemb
    FROM public.bora_mais_pagamentos WHERE NOT teste AND pago_em >= v_ini AND pago_em < v_fim;
  SELECT COALESCE(SUM(desconto), 0), count(*) INTO v_custo, v_n_benef
    FROM public.bora_mais_beneficios
   WHERE NOT teste AND criado_em >= v_ini AND criado_em < v_fim
     AND public.bora_mais_beneficio_conta(order_id);
  RETURN jsonb_build_object(
    'ligado', public.bora_mais_ligado(),
    'config', public.bora_mais_config(),
    'mes_inicio', v_ini, 'mes_fim', v_fim,
    'ativas', (SELECT count(*) FROM public.bora_mais_assinaturas WHERE NOT teste AND estado = 'ativa' AND fim_periodo > now()),
    'em_teste', (SELECT count(*) FROM public.bora_mais_assinaturas WHERE NOT teste AND estado = 'em_teste' AND fim_periodo > now()),
    'a_terminar', (SELECT count(*) FROM public.bora_mais_assinaturas WHERE NOT teste AND estado = 'a_terminar' AND fim_periodo > now()),
    'com_falha', (SELECT count(*) FROM public.bora_mais_assinaturas WHERE NOT teste AND estado = 'falhou'),
    'receita_mes_cents', v_receita,
    'iva_mes_cents', v_iva,
    'reembolsos_mes_cents', v_reemb,
    'custo_entregas_mes_cents', ROUND(v_custo * 100)::bigint,
    'entregas_gratis_mes', v_n_benef,
    'saldo_mes_cents', v_receita - v_iva - ROUND(v_custo * 100)::bigint);
END
$fn$;

CREATE OR REPLACE FUNCTION public.admin_bora_mais_lista(p_limite integer DEFAULT 500)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(l ORDER BY l->>'criada_em' DESC) FROM (
      SELECT jsonb_build_object(
        'id', a.id, 'user_id', a.user_id, 'email', u.email, 'plano', a.plano, 'estado', a.estado,
        'preco_cents', a.preco_cents, 'inicio_em', a.inicio_em, 'fim_periodo', a.fim_periodo,
        'cancelar_no_fim', a.cancelar_no_fim, 'cancelada_em', a.cancelada_em, 'teste', a.teste,
        'stripe_account', a.stripe_account, 'stripe_subscription_id', a.stripe_subscription_id,
        'criada_em', a.criada_em,
        'pago_cents', (SELECT COALESCE(SUM(p.valor_cents - p.reembolsado_cents), 0) FROM public.bora_mais_pagamentos p WHERE p.assinatura_id = a.id),
        'entregas_gratis', (SELECT count(*) FROM public.bora_mais_beneficios b WHERE b.assinatura_id = a.id),
        'poupado', (SELECT COALESCE(SUM(b.desconto), 0) FROM public.bora_mais_beneficios b WHERE b.assinatura_id = a.id)) AS l
        FROM public.bora_mais_assinaturas a
        LEFT JOIN auth.users u ON u.id = a.user_id
       WHERE a.estado <> 'anulada' OR a.stripe_subscription_id IS NOT NULL  -- anulada com subscrição Stripe aparece sempre
       ORDER BY a.criada_em DESC
       LIMIT GREATEST(1, LEAST(COALESCE(p_limite, 500), 5000))) s), '[]'::jsonb);
END
$fn$;

-- Ligar/desligar e mudar valores. Só as chaves conhecidas, com limites de bom senso.
CREATE OR REPLACE FUNCTION public.admin_bora_mais_configurar(p_ligado boolean DEFAULT NULL, p_config jsonb DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_uid   uuid := auth.uid();
  v_antes jsonb := public.bora_mais_config();
  v_nova  jsonb;
  v_k     text;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'FORBIDDEN'; END IF;
  IF p_config IS NOT NULL THEN
    FOR v_k IN SELECT jsonb_object_keys(p_config) LOOP
      IF v_k NOT IN ('preco_mensal_cents', 'preco_anual_cents', 'pedido_minimo_cents', 'primeiro_mes_gratis',
                     'dias_gratis', 'iva_pct', 'url_regresso', 'tipos') THEN
        RAISE EXCEPTION 'CHAVE_DESCONHECIDA: %', v_k;
      END IF;
    END LOOP;
    v_nova := v_antes || p_config;
    IF (v_nova->>'preco_mensal_cents')::int NOT BETWEEN 50 AND 5000
       OR (v_nova->>'preco_anual_cents')::int NOT BETWEEN 50 AND 50000
       OR (v_nova->>'pedido_minimo_cents')::int NOT BETWEEN 0 AND 10000
       OR (v_nova->>'dias_gratis')::int NOT BETWEEN 1 AND 90
       OR (v_nova->>'iva_pct')::numeric NOT BETWEEN 0 AND 30
       OR jsonb_typeof(v_nova->'primeiro_mes_gratis') <> 'boolean'
       OR jsonb_typeof(v_nova->'tipos') <> 'array' THEN
      RAISE EXCEPTION 'VALOR_INVALIDO';
    END IF;
    INSERT INTO public.platform_settings (key, value, updated_at, updated_by)
    VALUES ('bora_mais_config', v_nova, now(), v_uid)
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = v_uid;
  END IF;
  IF p_ligado IS NOT NULL THEN
    INSERT INTO public.platform_settings (key, value, updated_at, updated_by)
    VALUES ('feature_bora_mais', to_jsonb(p_ligado), now(), v_uid)
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = v_uid;
  END IF;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (v_uid, 'bora_mais_configurar', 'platform_settings', 'bora_mais',
          jsonb_build_object('ligado', p_ligado, 'antes', v_antes, 'depois', public.bora_mais_config()));
  RETURN jsonb_build_object('ok', true, 'ligado', public.bora_mais_ligado(), 'config', public.bora_mais_config());
END
$fn$;

-- 7. Revisão 07/12: a cobrança do Bora+ não é "pagamento órfão" ----------------------
-- Cada fatura da assinatura gera um payment_intent sem draft_id nem order_id; o stripe-webhook
-- (zona protegida, não tocado) grava então 'pagamento_sem_etiqueta' com gravidade 'high'. Este
-- gatilho só reclassifica o aviso quando o cliente da Stripe é o de uma assinatura Bora+ E a
-- descrição é a de uma fatura de assinatura ('Subscription creation/update/cycle'): passa a
-- 'bora_mais_cobranca', gravidade 'low', sem ligação a /admin/orphans. O aviso não se perde.
CREATE OR REPLACE FUNCTION public.bora_mais_reclassificar_aviso()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $fn$
DECLARE
  v_cus text := NEW.payload->>'customer';
  v_desc text := COALESCE(NEW.payload->>'description', '');
BEGIN
  IF NEW.event_type = 'pagamento_sem_etiqueta'
     AND v_cus IS NOT NULL
     AND v_desc ILIKE 'Subscription %'
     AND EXISTS (SELECT 1 FROM public.bora_mais_assinaturas a WHERE a.stripe_customer_id = v_cus) THEN
    NEW.event_type := 'bora_mais_cobranca';
    NEW.severity   := 'low';
    NEW.deep_link  := NULL;
    NEW.summary    := 'Bora+: ' || CASE WHEN NEW.payload->>'event_type' = 'payment_intent.succeeded'
                                        THEN 'cobrança da assinatura recebida'
                                        ELSE 'cobrança da assinatura falhou' END
                      || ' (' || replace(to_char(COALESCE(NULLIF((NEW.payload->>'amount_received')::numeric, 0),
                                                         (NEW.payload->>'amount')::numeric, 0) / 100.0, 'FM999990.00'), '.', ',')
                      || ' €). Não é pagamento órfão: não reembolsar.';
  END IF;
  RETURN NEW;
END
$fn$;

DO $trg$
BEGIN
  IF to_regclass('public.admin_notifications') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgname = 'admin_notifications_bora_mais_cobranca'
                        AND tgrelid = 'public.admin_notifications'::regclass) THEN
    CREATE TRIGGER admin_notifications_bora_mais_cobranca
      BEFORE INSERT ON public.admin_notifications
      FOR EACH ROW WHEN (NEW.event_type = 'pagamento_sem_etiqueta')
      EXECUTE FUNCTION public.bora_mais_reclassificar_aviso();
  END IF;
END
$trg$;

-- Permissões: tudo fechado; a app só chama bora_mais_estado; o painel só as admin_*;
-- a Edge Function (service_role) as de iniciar/sincronizar/consultar.
REVOKE ALL ON FUNCTION public.bora_mais_config() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_ligado() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_assinatura_viva(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_desconto_entrega(uuid, numeric, numeric, numeric, text, boolean, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_registar_beneficio() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_iniciar(uuid, text, boolean) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_sincronizar(uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_da_pessoa(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_por_conferir(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_estado() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_bora_mais_resumo(date) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.bora_mais_beneficio_conta(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.bora_mais_reclassificar_aviso() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_bora_mais_lista(integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_bora_mais_configurar(boolean, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.bora_mais_iniciar(uuid, text, boolean) TO service_role;
GRANT EXECUTE ON FUNCTION public.bora_mais_sincronizar(uuid, jsonb) TO service_role;
GRANT EXECUTE ON FUNCTION public.bora_mais_da_pessoa(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.bora_mais_por_conferir(integer) TO service_role;
GRANT EXECUTE ON FUNCTION public.bora_mais_estado() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_bora_mais_resumo(date) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_bora_mais_lista(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_bora_mais_configurar(boolean, jsonb) TO authenticated;
GRANT SELECT ON public.bora_mais_assinaturas, public.bora_mais_pagamentos, public.bora_mais_beneficios TO authenticated;
