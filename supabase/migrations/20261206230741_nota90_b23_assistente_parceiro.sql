-- Aplicada em produção a 2026-12-06; ficheiro recuperado de supabase_migrations.schema_migrations pela missão fecho-tudo-2026-12-07
-- Origem: supabase/migrations/PROPOSTA_20261206_nota90_b23_assistente_parceiro.sql (texto igual ao de produção).
-- =============================================================================
-- PROPOSTA (NÃO aplicada em produção) — nota-90 B23, 06/12/2026
-- Assistente do parceiro: perguntas em linguagem simples na app do parceiro
-- ("como correu a semana?", "que prato devo pôr em promoção?") respondidas com os
-- números da PRÓPRIA loja. Só leitura. O modelo é o Claude Haiku pela Edge Function
-- partner-assistente (_shared/claude.ts: porteiro ia_claude_pode + ia_gastos).
--
-- Os números vêm de public.partner_weekly_report_data (a mesma função do relatório
-- semanal de segunda, já em produção): semana passada (fechada) e semana em curso.
-- Nada aqui mexe em dinheiro: só LÊ o que o parceiro já vê na app.
--
-- O que cria:
--   1. platform_settings.feature_assistente_parceiro_ia (DESLIGADO) e
--      platform_settings.assistente_parceiro_racao_diaria (20 perguntas/loja/dia).
--   2. partner_assistente_perguntas — registo de cada pergunta (RLS: dono lê as
--      suas, admin lê tudo; só o servidor escreve).
--   3. partner_assistente_contexto(loja, agora) — números + texto para o modelo.
--   4. partner_assistente_pode(loja, utilizador) — interruptor + dono + ração do dia.
--      partner_assistente_reservar(loja, utilizador, pergunta, admin) — a mesma verificação
--      e a pergunta gravada NA MESMA transação, com tranca por loja (pedidos em paralelo
--      não passam a ração). A Edge Function preenche a resposta depois.
--   5. admin_assistente_parceiro_resumo(dias) e admin_assistente_parceiro_configurar
--      (painel admin, PT-BR; auditado em admin_audit_log).
-- =============================================================================

-- 1. Interruptor e ração ---------------------------------------------------------
INSERT INTO public.platform_settings (key, value, description, category)
VALUES ('feature_assistente_parceiro_ia', 'false'::jsonb,
        'Assistente do parceiro (IA Claude Haiku): perguntas sobre os números da própria loja. Desligado = o cartão não aparece na app do parceiro.',
        'parceiros'),
       ('assistente_parceiro_racao_diaria', '20'::jsonb,
        'Assistente do parceiro: máximo de perguntas por loja por dia (hora de Lisboa).',
        'parceiros')
ON CONFLICT (key) DO NOTHING;

-- 2. Registo -------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.partner_assistente_perguntas (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id  text NOT NULL REFERENCES public.restaurants(id) ON DELETE CASCADE,
  user_id     uuid,
  pergunta    text NOT NULL CHECK (char_length(pergunta) BETWEEN 1 AND 400),
  resposta    text,
  modelo      text,
  custo_usd   numeric NOT NULL DEFAULT 0,
  ok          boolean NOT NULL DEFAULT true,
  motivo      text,
  created_at  timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS partner_assistente_perguntas_loja_dia
  ON public.partner_assistente_perguntas (partner_id, created_at DESC);

ALTER TABLE public.partner_assistente_perguntas ENABLE ROW LEVEL SECURITY;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'partner_assistente_perguntas' and policyname = 'partner_assistente_perguntas_dono_le') then
    CREATE POLICY partner_assistente_perguntas_dono_le ON public.partner_assistente_perguntas
      FOR SELECT TO authenticated
      USING (EXISTS (SELECT 1 FROM public.restaurants r
                      WHERE r.id = partner_assistente_perguntas.partner_id
                        AND (r.user_ = auth.uid() OR r.user_id = auth.uid())));
  end if;
end $pol$;

do $pol$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public'
                   and tablename = 'partner_assistente_perguntas' and policyname = 'partner_assistente_perguntas_admin_le') then
    CREATE POLICY partner_assistente_perguntas_admin_le ON public.partner_assistente_perguntas
      FOR SELECT TO authenticated USING (public.is_admin());
  end if;
end $pol$;

REVOKE ALL ON public.partner_assistente_perguntas FROM PUBLIC, anon;
GRANT SELECT ON public.partner_assistente_perguntas TO authenticated;
GRANT ALL ON public.partner_assistente_perguntas TO service_role;

-- Euros como o parceiro lê: 1234.5 -> '1234,50 €'.
CREATE OR REPLACE FUNCTION public._assistente_euros(p numeric)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public' AS $$
  SELECT replace(to_char(ROUND(COALESCE(p, 0), 2), 'FM999999990.00'), '.', ',') || ' €';
$$;
REVOKE ALL ON FUNCTION public._assistente_euros(numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public._assistente_euros(numeric) TO authenticated, service_role;

-- 3. Os números e o texto para o modelo ------------------------------------------
-- Prato para promoção: entre os pratos da semana passada que NÃO estão em destaque,
-- o mais visto (pelo menos 5 vistas) que menos converte (pedidos/vistas < 20 %).
-- Muita gente a olhar e pouca a pedir = uma promoção pode empurrar.
-- Limite conhecido: partner_weekly_report_data só devolve os 15 pratos com mais pedidos
-- (LIMIT 15). Numa loja com mais de 15 pratos pedidos na semana, um prato muito visto e
-- pouco pedido pode ficar de fora; o texto para o modelo diz isso para ele não afirmar
-- que é o único candidato.
CREATE OR REPLACE FUNCTION public.partner_assistente_contexto(
  p_restaurant_id text,
  p_agora         timestamptz DEFAULT now()
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_passada  jsonb;
  v_agora    jsonb;
  v_promo    jsonb;
  v_top      jsonb;
  v_ped      int;
  v_ant      int;
  v_var      int;
  v_txt      text;
  v_hora     jsonb;
BEGIN
  -- Só o servidor (Edge Function, sem sessão) ou um admin: o dono passa pela Edge
  -- Function, que confirma que a loja é dele antes de chamar isto.
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;

  v_passada := public.partner_weekly_report_data(p_restaurant_id, NULL);
  IF COALESCE((v_passada->>'ok')::boolean, false) = false THEN
    RETURN jsonb_build_object('ok', false, 'error', COALESCE(v_passada->>'error', 'sem_dados'));
  END IF;
  v_agora := public.partner_weekly_report_data(p_restaurant_id, p_agora);

  v_ped := COALESCE((v_passada->>'pedidos')::int, 0);
  v_ant := COALESCE((v_passada->>'pedidos_semana_anterior')::int, 0);
  v_var := CASE WHEN v_ant > 0 THEN ROUND((v_ped - v_ant) * 100.0 / v_ant)::int END;

  SELECT p INTO v_top
    FROM jsonb_array_elements(COALESCE(v_passada->'pratos', '[]'::jsonb)) p
   WHERE COALESCE((p->>'pedidos')::int, 0) > 0
   ORDER BY (p->>'pedidos')::int DESC, (p->>'vistas')::int DESC, p->>'nome'
   LIMIT 1;

  SELECT jsonb_build_object(
           'nome', p->>'nome',
           'vistas', (p->>'vistas')::int,
           'pedidos', (p->>'pedidos')::int,
           'conversao_pct', ROUND((p->>'pedidos')::numeric * 100 / NULLIF((p->>'vistas')::numeric, 0))::int)
    INTO v_promo
    FROM jsonb_array_elements(COALESCE(v_passada->'pratos', '[]'::jsonb)) p
   WHERE COALESCE((p->>'em_destaque')::boolean, false) = false
     AND COALESCE((p->>'vistas')::int, 0) >= 5
     AND (p->>'pedidos')::numeric / NULLIF((p->>'vistas')::numeric, 0) < 0.20
   ORDER BY (p->>'vistas')::int DESC,
            (p->>'pedidos')::numeric / NULLIF((p->>'vistas')::numeric, 0),
            p->>'nome'
   LIMIT 1;

  v_hora := v_passada->'hora_pico';

  v_txt := concat_ws(E'\n',
    'Loja: ' || COALESCE(v_passada#>>'{loja,nome}', p_restaurant_id),
    'SEMANA PASSADA (' || COALESCE(v_passada#>>'{semana,inicio_txt}', '') || ' a '
      || COALESCE(v_passada#>>'{semana,fim_txt}', '') || '):',
    '- Pedidos: ' || v_ped
      || CASE WHEN v_var IS NULL THEN ' (sem pedidos na semana antes, não há comparação)'
              ELSE ' (semana antes: ' || v_ant || '; variação ' || CASE WHEN v_var > 0 THEN '+' ELSE '' END || v_var || '%)' END,
    '- Vendas: ' || public._assistente_euros((v_passada->>'vendas')::numeric),
    '- Parte da loja: ' || public._assistente_euros((v_passada->>'parte_loja')::numeric),
    '- Acerto da semana: ' || public._assistente_euros(ABS((v_passada->>'acerto_liquido')::numeric))
      || CASE v_passada->>'acerto_sentido'
           WHEN 'bora_pays_partner' THEN ' (o Bora paga à loja)'
           WHEN 'partner_pays_bora' THEN ' (a loja paga ao Bora)'
           ELSE ' (nada a acertar)' END,
    '- Prato mais vendido: ' || COALESCE((v_top->>'nome') || ' (' || (v_top->>'pedidos') || ' pedidos)', 'nenhum'),
    '- Hora com mais pedidos: ' || COALESCE((v_hora->>'hora') || 'h (' || (v_hora->>'pedidos') || ' pedidos)', 'sem dados'),
    '- Prato para promoção: ' || COALESCE((v_promo->>'nome') || ' (' || (v_promo->>'vistas') || ' vistas, '
         || (v_promo->>'pedidos') || ' pedidos, conversão ' || (v_promo->>'conversao_pct') || '%)',
         'nenhum com vistas suficientes (precisa de 5 vistas e menos de 20% de conversão)')
      || ' [escolhido entre os 15 pratos com mais pedidos]',
    'Pratos (pedidos / vistas; só os 15 com mais pedidos): ' || COALESCE((
       SELECT string_agg((p->>'nome') || ' ' || (p->>'pedidos') || '/' || (p->>'vistas'), '; ')
         FROM jsonb_array_elements(COALESCE(v_passada->'pratos', '[]'::jsonb)) p), 'sem dados'),
    'SEMANA EM CURSO (' || COALESCE(v_agora#>>'{semana,inicio_txt}', '') || ' até hoje):',
    '- Pedidos: ' || COALESCE(v_agora->>'pedidos', '0'),
    '- Vendas: ' || public._assistente_euros((v_agora->>'vendas')::numeric)
  );

  RETURN jsonb_build_object(
    'ok', true,
    'loja', v_passada->'loja',
    'factos', jsonb_build_object(
      'semana_passada', jsonb_build_object(
        'inicio_txt', v_passada#>>'{semana,inicio_txt}',
        'fim_txt', v_passada#>>'{semana,fim_txt}',
        'pedidos', v_ped,
        'pedidos_semana_anterior', v_ant,
        'variacao_pct', v_var,
        'vendas', (v_passada->>'vendas')::numeric,
        'parte_loja', (v_passada->>'parte_loja')::numeric,
        'acerto_liquido', (v_passada->>'acerto_liquido')::numeric,
        'acerto_sentido', v_passada->>'acerto_sentido',
        'prato_top', v_top,
        'hora_pico', v_hora),
      'esta_semana', jsonb_build_object(
        'inicio_txt', v_agora#>>'{semana,inicio_txt}',
        'pedidos', COALESCE((v_agora->>'pedidos')::int, 0),
        'vendas', COALESCE((v_agora->>'vendas')::numeric, 0)),
      'promocao', v_promo),
    'contexto', v_txt
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.partner_assistente_contexto(text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_assistente_contexto(text, timestamptz) TO authenticated, service_role;

-- 4. Pode perguntar? (interruptor + dono + ração do dia) --------------------------
CREATE OR REPLACE FUNCTION public.partner_assistente_pode(
  p_restaurant_id text,
  p_user_id       uuid
) RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_ligado boolean;
  v_racao  int;
  v_usadas int;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  SELECT COALESCE((value #>> '{}')::boolean, false) INTO v_ligado
    FROM public.platform_settings WHERE key = 'feature_assistente_parceiro_ia';
  SELECT GREATEST(0, COALESCE((value #>> '{}')::int, 20)) INTO v_racao
    FROM public.platform_settings WHERE key = 'assistente_parceiro_racao_diaria';
  v_ligado := COALESCE(v_ligado, false);
  v_racao := COALESCE(v_racao, 20);

  SELECT COUNT(*) INTO v_usadas
    FROM public.partner_assistente_perguntas q
   WHERE q.partner_id = p_restaurant_id
     AND (q.created_at AT TIME ZONE 'Europe/Lisbon')::date = (now() AT TIME ZONE 'Europe/Lisbon')::date;

  IF NOT v_ligado THEN
    RETURN jsonb_build_object('pode', false, 'motivo', 'desligado', 'usadas', v_usadas, 'racao', v_racao);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.restaurants r WHERE r.id = p_restaurant_id
                   AND (r.user_ = p_user_id OR r.user_id = p_user_id)) THEN
    RETURN jsonb_build_object('pode', false, 'motivo', 'nao_e_a_tua_loja', 'usadas', v_usadas, 'racao', v_racao);
  END IF;
  IF v_usadas >= v_racao THEN
    RETURN jsonb_build_object('pode', false, 'motivo', 'racao_esgotada', 'usadas', v_usadas, 'racao', v_racao);
  END IF;
  RETURN jsonb_build_object('pode', true, 'motivo', null, 'usadas', v_usadas, 'racao', v_racao);
END;
$function$;

REVOKE ALL ON FUNCTION public.partner_assistente_pode(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_assistente_pode(text, uuid) TO authenticated, service_role;

-- 4b. Reservar a pergunta (verificação + registo atómicos) --------------------------
-- A tranca por loja (pg_advisory_xact_lock) põe em fila os pedidos em paralelo da mesma
-- loja: cada um conta as perguntas já reservadas pelos anteriores. A linha nasce com
-- ok=false e motivo 'em_curso'; a Edge Function preenche resposta/modelo/custo no fim.
-- p_admin: a Edge Function passa is_admin() do utilizador; o admin passa por cima do
-- dono e da ração (é ele que testa), mas a pergunta conta na mesma. O interruptor manda
-- sempre.
CREATE OR REPLACE FUNCTION public.partner_assistente_reservar(
  p_restaurant_id text,
  p_user_id       uuid,
  p_pergunta      text,
  p_admin         boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_pode   jsonb;
  v_motivo text;
  v_id     uuid;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtext('partner_assistente:' || COALESCE(p_restaurant_id, '')));
  v_pode := public.partner_assistente_pode(p_restaurant_id, p_user_id);
  v_motivo := v_pode->>'motivo';
  IF v_motivo = 'desligado'
     OR (v_motivo IN ('nao_e_a_tua_loja', 'racao_esgotada') AND NOT COALESCE(p_admin, false)) THEN
    RETURN v_pode || jsonb_build_object('pergunta_id', NULL);
  END IF;
  INSERT INTO public.partner_assistente_perguntas (partner_id, user_id, pergunta, ok, motivo)
  VALUES (p_restaurant_id, p_user_id, left(p_pergunta, 400), false, 'em_curso')
  RETURNING id INTO v_id;
  RETURN v_pode || jsonb_build_object('pode', true, 'pergunta_id', v_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.partner_assistente_reservar(text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_assistente_reservar(text, uuid, text, boolean) TO authenticated, service_role;

-- 5. Painel admin (PT-BR) ----------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_assistente_parceiro_resumo(p_dias int DEFAULT 7)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_desde timestamptz := now() - make_interval(days => GREATEST(1, LEAST(COALESCE(p_dias, 7), 90)));
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  RETURN jsonb_build_object(
    'ligado', COALESCE((SELECT (value #>> '{}')::boolean FROM public.platform_settings
                         WHERE key = 'feature_assistente_parceiro_ia'), false),
    'racao', COALESCE((SELECT (value #>> '{}')::int FROM public.platform_settings
                        WHERE key = 'assistente_parceiro_racao_diaria'), 20),
    'dias', GREATEST(1, LEAST(COALESCE(p_dias, 7), 90)),
    'total', (SELECT COUNT(*) FROM public.partner_assistente_perguntas WHERE created_at >= v_desde),
    'sem_ia', (SELECT COUNT(*) FROM public.partner_assistente_perguntas WHERE created_at >= v_desde AND NOT ok),
    'custo_usd', (SELECT ROUND(COALESCE(SUM(custo_usd), 0), 4) FROM public.partner_assistente_perguntas WHERE created_at >= v_desde),
    'lojas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('partner_id', x.partner_id, 'nome', x.nome,
                                          'perguntas', x.n, 'custo_usd', x.custo) ORDER BY x.n DESC, x.nome)
        FROM (SELECT q.partner_id, MAX(r.name) AS nome, COUNT(*) AS n, ROUND(SUM(q.custo_usd), 4) AS custo
                FROM public.partner_assistente_perguntas q
                LEFT JOIN public.restaurants r ON r.id = q.partner_id
               WHERE q.created_at >= v_desde
               GROUP BY q.partner_id) x), '[]'::jsonb),
    'ultimas', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('quando', y.created_at, 'loja', y.nome, 'pergunta', y.pergunta,
                                          'resposta', y.resposta, 'ok', y.ok, 'motivo', y.motivo,
                                          'modelo', y.modelo, 'custo_usd', y.custo_usd) ORDER BY y.created_at DESC)
        FROM (SELECT q.*, r.name AS nome
                FROM public.partner_assistente_perguntas q
                LEFT JOIN public.restaurants r ON r.id = q.partner_id
               WHERE q.created_at >= v_desde
               ORDER BY q.created_at DESC LIMIT 100) y), '[]'::jsonb)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_assistente_parceiro_resumo(int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_assistente_parceiro_resumo(int) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_assistente_parceiro_configurar(
  p_ligado boolean DEFAULT NULL,
  p_racao  int     DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'forbidden' USING ERRCODE = '42501';
  END IF;
  IF p_racao IS NOT NULL AND (p_racao < 0 OR p_racao > 500) THEN
    RAISE EXCEPTION 'racao_invalida' USING ERRCODE = '22023';
  END IF;
  IF p_ligado IS NOT NULL THEN
    INSERT INTO public.platform_settings (key, value, category, updated_at, updated_by)
    VALUES ('feature_assistente_parceiro_ia', to_jsonb(p_ligado), 'parceiros', now(), auth.uid())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = auth.uid();
  END IF;
  IF p_racao IS NOT NULL THEN
    INSERT INTO public.platform_settings (key, value, category, updated_at, updated_by)
    VALUES ('assistente_parceiro_racao_diaria', to_jsonb(p_racao), 'parceiros', now(), auth.uid())
    ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now(), updated_by = auth.uid();
  END IF;
  INSERT INTO public.admin_audit_log (admin_id, action, entity_type, entity_id_text, details)
  VALUES (auth.uid(), 'assistente_parceiro_configurar', 'platform_settings', 'feature_assistente_parceiro_ia',
          jsonb_build_object('ligado', p_ligado, 'racao', p_racao));
  RETURN jsonb_build_object('ok', true);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_assistente_parceiro_configurar(boolean, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_assistente_parceiro_configurar(boolean, int) TO authenticated;
